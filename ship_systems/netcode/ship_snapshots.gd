class_name ShipSnapshots
extends RefCounted
## One ship's motion as tick-stamped snapshots (netcode slices N4b/N4c), not
## through the MultiplayerSynchronizer (it sends motion only when a ship
## appears). Each Ship owns one (Ship.snapshots). The server sends them every
## INTERVAL_TICKS (send); clients keep them in a SnapshotBuffer and draw the
## ship from them a little in the past (draw). The pilot's own client predicts
## its ship instead and ignores them. The RPC itself, Ship._receive_snapshot,
## stays on the ship: Godot routes RPCs by node path.

## Ticks between snapshots: 2 at 60 Hz, so 30 a second. That is for a ship near
## the client's player; further out each client gets them less often (interest
## tiers, interval_for), which a crowded system's bandwidth needs. Clients draw a
## distant ship between sparser snapshots, and past the newest for a little.
const INTERVAL_TICKS := 2
## Within this, full rate (metres from the ship the client's player is aboard).
const NEAR_METRES := 5000.0
## Within this, MID_TICKS (10 a second); beyond it, FAR_TICKS (under 4).
const MID_METRES := 25000.0
const MID_TICKS := 6
const FAR_TICKS := 16  # Multiples of INTERVAL_TICKS, the pace sends are checked at.
const REPORT_TICKS := 300  # Every 5 s at 60 Hz.

## A snapshot's motion as bytes (encode_state): origin 3 doubles (it is far from
## the origin), basis 3 columns of 3 floats (so scale survives too), linear and
## angular velocity 3 floats each. As Variants the same arguments were about 150
## bytes; this is 84, to every client, 30 a second for each nearby ship.
const STATE_BYTES := 84
const _ORIGIN_AT := 0
const _BASIS_AT := 24
const _LINEAR_AT := 60
const _ANGULAR_AT := 72

## Client: this ship's snapshots, in tick order.
var buffer := SnapshotBuffer.new(1.0 / 60.0)
## Client: draws it relative to the body it moves with (star systems 2c).
var frame := FrameShift.new()
## When snapshots arrive, so when to draw from them. Shared by every ship in
## the Galaxy (Ship._ready sets it); a ship on its own (tests) keeps its own.
var clock := SnapshotClock.new()
## Set to treat this machine as a client that draws this ship (unit tests).
var drawing_forced := false
## Server: the tick of the last snapshot sent.
var last_sent_tick := -INTERVAL_TICKS
## Server: peer -> the tick of the last snapshot sent to it.
var _last_sent_to: Dictionary[int, int] = {}

var _ship: Ship
var _drawn := false  # Client: drawn from snapshots, kinematic.
var _hidden := false  # Client: hidden here until drawn from a snapshot (draw).
## Client: drawn from a snapshot, or flown here (predicted), at least once: from
## then on it is never hidden, only held where it was (as before 2026-12-09).
var _placed := false
var _drawn_velocity := Vector3.ZERO  # Client: of the moment last drawn.
var _drawn_frames := 0  # Since the last drawing report.
var _drawn_behind := 0.0  # Summed ticks behind the newest snapshot.
var _drawn_past_newest := 0  # Frames drawn past the newest (extrapolated).
var _next_report_tick := 0


func _init(ship: Ship) -> void:
	_ship = ship


## Server, after each tick loop: sends the ship's state at [param last_tick]
## (the tick after the one just run: Ship._after_tick_loop) to the clients
## that should have it, when one is due.
func send(last_tick: int) -> void:
	if not is_due(last_tick):
		return
	last_sent_tick = last_tick
	var pilot := _ship.remote_pilot()
	var knows := Callable()
	var galaxy := _ship.galaxy
	if galaxy:
		knows = func(peer: int) -> bool: return galaxy.interest.knows(peer, _ship)
	var turrets := _ship.guns.encode_turret_angles()  # 4 bytes a turret; empty for most ships.
	for peer in recipients(_ship.multiplayer.get_peers(), pilot.multiplayer_id if pilot else 0, knows):
		if due_for(peer, last_tick, _interval_to(peer, galaxy)):
			_ship._receive_snapshot.rpc_id(peer, last_tick,
					encode_state(_ship.global_transform, _ship.motion_velocity(), _ship.angular_velocity), turrets)


## Server: [param t], [param linear] and [param angular] as STATE_BYTES, for
## Ship._receive_snapshot. Single precision is enough for the rest: a drawn ship
## is 100 ms behind anyway (decode_state).
static func encode_state(t: Transform3D, linear: Vector3, angular: Vector3) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(STATE_BYTES)
	b.encode_double(_ORIGIN_AT, t.origin.x)
	b.encode_double(_ORIGIN_AT + 8, t.origin.y)
	b.encode_double(_ORIGIN_AT + 16, t.origin.z)
	_encode_vector(b, _BASIS_AT, t.basis.x)
	_encode_vector(b, _BASIS_AT + 12, t.basis.y)
	_encode_vector(b, _BASIS_AT + 24, t.basis.z)
	_encode_vector(b, _LINEAR_AT, linear)
	_encode_vector(b, _ANGULAR_AT, angular)
	return b


## Client: the state in [param bytes] (encode_state) as a FlightState, or null
## when it isn't exactly one state.
static func decode_state(bytes: Variant) -> FlightIntegrator.FlightState:
	if not bytes is PackedByteArray or (bytes as PackedByteArray).size() != STATE_BYTES:
		return null
	var b: PackedByteArray = bytes
	var s := FlightIntegrator.FlightState.new()
	var origin := Vector3(b.decode_double(_ORIGIN_AT), b.decode_double(_ORIGIN_AT + 8),
			b.decode_double(_ORIGIN_AT + 16))
	s.transform = Transform3D(Basis(_decode_vector(b, _BASIS_AT), _decode_vector(b, _BASIS_AT + 12),
			_decode_vector(b, _BASIS_AT + 24)), origin)
	s.linear_velocity = _decode_vector(b, _LINEAR_AT)
	s.angular_velocity = _decode_vector(b, _ANGULAR_AT)
	return s


static func _encode_vector(b: PackedByteArray, at: int, v: Vector3) -> void:
	b.encode_float(at, v.x)
	b.encode_float(at + 4, v.y)
	b.encode_float(at + 8, v.z)


static func _decode_vector(b: PackedByteArray, at: int) -> Vector3:
	return Vector3(b.decode_float(at), b.decode_float(at + 4), b.decode_float(at + 8))


## Server: ticks between this ship's snapshots for a ship [param distance]
## metres from the client's player (interest tiers).
static func interval_for(distance: float) -> int:
	if distance < NEAR_METRES:
		return INTERVAL_TICKS
	return MID_TICKS if distance < MID_METRES else FAR_TICKS


## Server: whether [param peer], sent one every [param interval] ticks, is due
## a snapshot after [param last_tick]; if so it is counted as sent.
func due_for(peer: int, last_tick: int, interval: int) -> bool:
	if last_tick - _last_sent_to.get(peer, -interval) < interval:
		return false
	_last_sent_to[peer] = last_tick
	return true


## Server: the interval for [param peer], from how far this ship is from the
## ship its player is aboard (full rate when that isn't known).
func _interval_to(peer: int, galaxy: Galaxy) -> int:
	var viewpoint: Node3D = galaxy.interest.viewpoint(peer) as Node3D if galaxy else null
	if viewpoint == null or not is_instance_valid(viewpoint):
		return INTERVAL_TICKS
	return interval_for(viewpoint.global_position.distance_to(_ship.global_position))


## Server: whether a snapshot goes out after [param last_tick]. Counted from
## the last one sent, since a loop can run several ticks at once.
func is_due(last_tick: int) -> bool:
	return last_tick - last_sent_tick >= INTERVAL_TICKS


## Server: the peers a snapshot goes to: those that confirmed they have this
## ship (ShipInterest.confirmed, so the RPC finds it) and are still
## [param connected], except [param pilot_peer], who predicts the ship and gets
## its own state, and any that [param knows] (peer -> bool, Galaxy.interest)
## says aren't told about it (netcode N5). Peers that left are forgotten.
func recipients(connected: Array, pilot_peer: int, knows := Callable()) -> Array[int]:
	var out: Array[int] = []
	for peer in _ship.interest.confirmed.keys():
		if not peer in connected:
			_ship.interest.forget(peer)
			_last_sent_to.erase(peer)
		elif peer != pilot_peer and (not knows.is_valid() or knows.call(peer)):
			out.append(peer)
	return out


## Client: keeps a snapshot, which arrived at this machine's clock
## [param local_now], for drawing the ship (draw). The newest also sets the
## clock: a late one would make the server look further behind than it is.
## Ignored for the ship this client predicts.
func take(tick: int, s: FlightIntegrator.FlightState, local_now: float) -> void:
	if _ship.is_predicted_here():
		return
	if not buffer.push(tick, s) or tick != buffer.newest_tick():
		return
	clock.observe(tick, local_now)
	if buffer.size() == 1:
		Log.log(["First snapshot for ", _ship.name, " (server tick ", tick, ")"], Log.MessageType.INFO)


## True on a client for a ship it doesn't predict: drawn from snapshots.
func is_drawn_here() -> bool:
	if _ship.is_predicted_here():
		return false
	return drawing_forced or not _ship.multiplayer.is_server()


## Client, each frame: a ship nobody here predicts is drawn from its snapshots
## at the clock's moment, [constant SnapshotClock.DELAY_TICKS] behind the newest
## (netcode slice N4c), instead of being flown here. When this client starts
## predicting it (our player took the helm), it stays frozen until the server's
## first state for the pilot lets it go (ShipReconciler.reconcile), as on a launch
## arm.
##
## [param local_now] is this machine's steady clock in ticks
## (SnapshotClock.local_now), not NetworkTime.tick: netfox runs a client's ticks
## a little fast or slow to catch up with the server, and doesn't tick before a
## game starts, so snapshots measured against it said the server was further
## ahead than it was and ships were drawn past their newest.
##
## Until its first snapshot is drawn, a ship new here is hidden, unless our
## player is aboard. Spawned here (a launch, a contact coming into range) it
## sits where the server had it at a tick the spawn doesn't say, in zone
## coordinates: beside Babylon 5, which moves on 37.6 m a tick, it was drawn
## drifting up to ~400 m off for the round trip to its first snapshot (frame
## run, 2026-12-09). A ship we flew and left keeps its old place until then.
func draw(local_now: float) -> void:
	if not is_drawn_here():
		_placed = true
		_unhide()
		if _drawn:
			_drawn = false
			_ship.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC  # As the launch arms freeze.
			if _ship.is_predicted_here():
				_ship.reconciler.start_settling()  # Our player took the helm: held until the clock settles.
		return
	if clock.has_estimate():
		var at := clock.render_tick(local_now)
		if show(at, Galaxy.rails_tick(_ship)):
			_note_drawn(at)
	if _placed:
		return
	if _local_player_aboard():
		_unhide()  # Not the ship round our own player.
	elif not _hidden and _ship.visible:
		_hidden = true
		_ship.visible = false


## True when this machine's player is aboard (crew, passenger, gunner).
func _local_player_aboard() -> bool:
	var crew := _ship.get_node_or_null(^"Crew")
	if crew == null:
		return false
	for c in crew.get_children():
		var character := c as Character
		if character and character.is_player() and character._plays_here():
			return true
	return false


## Shows the ship again if draw hid it (only then: something else may hide it).
func _unhide() -> void:
	if _hidden:
		_hidden = false
		_ship.visible = true


## Puts the ship where its snapshots have it at server tick [param at],
## kinematic: Jolt doesn't fly it, but other bodies still hit it. Its velocities
## are zeroed: on a kinematic body they would be a conveyor-belt surface
## velocity. So on a client another ship's linear_velocity reads zero: code that
## needs it there (a lead indicator, a target's speed) asks velocity(). False
## with no snapshots of this ship yet (it stays as it spawned).
##
## In a system with bodies it is drawn relative to its body (FrameShift) as
## that body is shown at server tick [param shown] (Galaxy.rails_tick): NAN
## leaves it where the snapshots have it.
func show(at: float, shown := NAN) -> bool:
	var s := buffer.sample(at)
	if s == null:
		return false
	if not is_nan(shown):
		var system := _ship.get_current_system()
		var ephemeris := system.ephemeris if system else null
		if ephemeris:
			# Before its oldest snapshot the buffer gives that snapshot: shifted
			# from its own tick, so it keeps its offset from the body. From `at`,
			# a new ship's first snapshot, a few ticks on, was drawn that many
			# ticks of B5's motion off (188 m after a launch).
			var then := maxf(at, buffer.oldest_tick())
			s.transform.origin += frame.shift(ephemeris, s.transform.origin, then, shown, NetworkTime.tick)
			s.linear_velocity += frame.velocity_shift(ephemeris, then, shown)
	if not _drawn:
		_drawn = true
		_ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		_ship.freeze = true
		_ship.linear_velocity = Vector3.ZERO
		_ship.angular_velocity = Vector3.ZERO
	_drawn_velocity = s.linear_velocity
	_ship.place(s.transform)
	_placed = true
	_unhide()
	_ship.guns.show_turret_angles(s.turret_angles)  # Turned as at that moment too.
	return true


## The ship's velocity as this machine shows it: its snapshots' where it is drawn
## from them (its linear_velocity is zero there: show), else the body's own.
func velocity() -> Vector3:
	return _drawn_velocity if _drawn else _ship.linear_velocity


## Client: every 5 s, how far behind its newest snapshot the ship was drawn and
## how often it ran past it (a late or lost snapshot, so extrapolated).
func _note_drawn(at: float) -> void:
	_drawn_frames += 1
	_drawn_behind += buffer.newest_tick() - at
	if at > buffer.newest_tick():
		_drawn_past_newest += 1
	if NetworkTime.tick >= _next_report_tick:
		_next_report_tick = NetworkTime.tick + REPORT_TICKS
		Log.log(["Drawing ", _ship.name, ": ", "%.1f" % (_drawn_behind / _drawn_frames),
				" ticks behind the newest snapshot, ", _drawn_past_newest, " of ", _drawn_frames,
				" frames past it"], Log.MessageType.INFO)
		_drawn_frames = 0
		_drawn_behind = 0.0
		_drawn_past_newest = 0
