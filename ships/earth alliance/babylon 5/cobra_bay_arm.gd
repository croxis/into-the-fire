extends Node3D
## One of Babylon 5's cobra bay launch arms. It runs on the clock, not on timers
## and free-running animations: given a ship, the server notes the tick the
## deploy starts (WAIT_TICKS on) and tells the clients that know the station;
## each machine then poses the arm from time (update_to), the server by its
## tick and a client at the moment it draws the station (Galaxy.shown_tick). So
## every client's arm is where the server's is at that moment. The server holds
## the ship at the arm's spawn point until the deploy ends, then lets it go.
##
## The bays turn past parts of the station that don't (Babylon 5's upper frame).
## While one would be in the ship's way, the deploy starts later: the launch is
## held (owner, 2026-12-27), not moved to another bay.

## Ticks from a ship arriving to the arm swinging out: one second.
const WAIT_TICKS := 60
## Speed the ship leaves the arm at, along its nose (about Babylon 5's spin
## at the bays).
const LAUNCH_SPEED := 30.0
## How far out of the bay the way must be clear, in metres: 17 s at LAUNCH_SPEED.
const CLEAR_WAY := 500.0
## Room to leave on every side of the ship, in metres: pilots steer at once.
const CLEAR_MARGIN := 25.0
## Ticks between the moments tried for a clear way (Babylon 5 turns 1.1 degrees).
const CLEAR_STEP := 15

var is_empty := false:
	get:
		if $"loading/loadingexternder/extender-rotating/spawn_point".get_child_count() == 0 and is_ready:
			return true
		return false

var is_ready := true

## Server: the ship on the arm, until the deploy lets it go.
var ship: Ship
## The server tick the deploy animation starts, or -1 with no launch under way.
var deploy_start_tick := -1
## Server: how much longer than usual this launch waits for a clear way, in seconds.
var held_seconds := 0.0
## Client: the launching ship's name (it may not have spawned here yet).
var _ship_name := ""
## Client: where this arm last put our own still-frozen ship, relative to the
## station, or null. Each tick carries it along with the station (_on_tick).
var _own_from_station: Variant = null
## Client: the swing is over and our still-frozen ship is held where it ended.
var _holding := false


func _enter_tree() -> void:
	if not NetworkTime.on_tick.is_connected(_on_tick):
		NetworkTime.on_tick.connect(_on_tick)


func _exit_tree() -> void:
	if NetworkTime.on_tick.is_connected(_on_tick):
		NetworkTime.on_tick.disconnect(_on_tick)


func _process(_delta: float) -> void:
	if deploy_start_tick >= 0:
		update_to(Galaxy.shown_tick(self))


## Each tick the held ship moves with the station: the server's, and on the
## pilot's client their own still-frozen one. Babylon 5 on rails moves 37.6 m a
## tick, and a frame can run several ticks: placed only each frame, the ship
## fell behind its arm in between (by 75 m at the pilot's release, which
## reconciles after a frame's ticks, before _process).
func _on_tick(_dt: float, tick: int) -> void:
	if ship:
		var ticks := System.steps_at(self, tick)
		if ticks > 0:
			ship.place(_held_transform_after(tick + ticks - 1))
		return
	var own := _own_ship_here() if _own_from_station != null else null
	if own and own.freeze and own.held_by_local_arm:
		own.place(_station_after(tick) * (_own_from_station as Transform3D))


## Server: [param _newship] launches from this arm.
func spawn_ship(_newship: Ship):
	if not is_empty:
		Log.log(["NOT EMPTY!", name], Log.MessageType.WARNING)
		return
	ship = _newship
	ship.freeze = true
	is_ready = false
	var held := _ticks_until_clear(NetworkTime.tick + WAIT_TICKS)
	held_seconds = held * NetworkTime.ticktime
	deploy_start_tick = NetworkTime.tick + WAIT_TICKS + held
	_place_ship()
	# Moved over each step, as the station is, not put a tick (46 m) ahead before it: a
	# neighbour let go just then hit it and lost the station's speed.
	ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var station := _station()
	ship.left_arm_of = station.ship_id if station else 0
	if multiplayer.has_multiplayer_peer() and station:
		for peer in multiplayer.get_peers():
			if station.interest.is_known_to(peer):
				_deploy.rpc_id(peer, deploy_start_tick, String(ship.name))
	Log.detail(Log.Category.SHIPS, ["Spawn Ship:", _newship])


## Server: how many ticks after [param start] the deploy must start for the ship to
## have a clear way out when it is let go. At most one turn of the section: with no
## clear moment in it the ship goes at once, rather than never.
func _ticks_until_clear(start: int) -> int:
	var station := _station()
	var section := _section()
	if station == null or section == null or is_zero_approx(section.rpm):
		return 0  # Nothing changes by waiting.
	# Where it is let go, on the station as the section is turned now.
	_pose("deploy", deploy_ticks() * NetworkTime.ticktime)
	var to_station := station.global_transform.orthonormalized().affine_inverse()
	var release := to_station * _spawn_transform()
	_pose("deploy", 0.0)

	var hull: Array[PhysicsBody3D] = [station]
	hull.append_array(OrbitRails.hull_of(station))  # Not what turns with the bay.
	var way := CapsuleShape3D.new()
	way.radius = ship.visual_radius() + CLEAR_MARGIN
	way.height = CLEAR_WAY + 2.0 * way.radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = way
	# The hull is where the last step left it, a tick behind the nodes on rails (46 m).
	var station_now: Transform3D = PhysicsServer3D.body_get_state(station.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM)
	station_now = station_now.orthonormalized()
	var axis := to_station * section.global_transform.orthonormalized()
	var let_go := start + ceili(deploy_ticks())
	var others: Array[RID] = [ship.get_rid()]
	var turn := ceili(60.0 / absf(section.rpm) / NetworkTime.ticktime)
	for held in range(0, turn, CLEAR_STEP):
		var angle := RotatingSection.angle_at(section._start_angle, section.rpm, let_go + held, NetworkTime.ticktime)
		var turned := Basis(Vector3.BACK, angle - section.rotation.z)
		var from := station_now * axis * Transform3D(turned) * axis.affine_inverse() * release
		var out := -from.basis.z  # It gets no push from the turning (update_to).
		query.transform = Transform3D(Basis(Quaternion(Vector3.UP, out)), from.origin + out * CLEAR_WAY * 0.5)
		if not _touches(query, hull, others):
			return held
	Log.log(["No clear way out of ", name, " on ", station.name, ": launching anyway"], Log.MessageType.WARNING)
	return 0


## Whether [param query] touches one of [param hull]. Anything else it finds goes in
## [param others], not looked for again: a query returns only so many.
func _touches(query: PhysicsShapeQueryParameters3D, hull: Array[PhysicsBody3D], others: Array[RID]) -> bool:
	var space := get_world_3d().direct_space_state
	while true:
		query.exclude = others
		var hits := space.intersect_shape(query)
		if hits.is_empty():
			return false
		for hit in hits:
			if hit.collider in hull:
				return true
			others.append(hit.rid)
	return false


## Clients: this arm launches [param ship_name], its deploy starting at server
## tick [param start_tick].
@rpc("authority", "call_remote", "reliable")
func _deploy(start_tick: int, ship_name: String) -> void:
	deploy_start_tick = start_tick
	_ship_name = ship_name
	_own_from_station = null
	_holding = false
	is_ready = false


## Poses the arm for server tick [param server_ticks] (fractional): waiting,
## swinging out with the ship, or swinging back. The server lets the ship go
## as the deploy ends.
func update_to(server_ticks: float) -> void:
	if deploy_start_tick < 0:
		return
	var ticks := server_ticks - deploy_start_tick
	var tick_seconds := NetworkTime.ticktime
	var own := _own_ship_here()
	if ticks < deploy_ticks():
		_pose("deploy", maxf(ticks, 0.0) * tick_seconds)
		_place_ship()
		# The pilot's client: their ship rides this arm, drawn with the station,
		# while the server still holds it. Its release can arrive before this
		# arm (drawn in the past) ends the swing: from then on prediction flies it.
		if own and own.freeze:
			own.held_by_local_arm = true
			_place_own(own, _spawn_transform())
		elif own:
			own.held_by_local_arm = false
		return
	if own and own.freeze:
		# Our swing (drawn about 100 ms in the past) ended before the server's
		# release arrived: hold the ship where the swing left it, moving with
		# the station. At the server's frozen states, latency old, it would fall
		# behind a station on rails by its speed times the latency (~400 m).
		if not _holding:  # Where the swing ends, wherever the last frame drew it.
			_pose("deploy", deploy_ticks() * tick_seconds)
			_place_own(own, _spawn_transform())
			_holding = true
		own.held_by_local_arm = true
		var station := _station()
		if station:
			own.place(station.global_transform.orthonormalized() * (_own_from_station as Transform3D))
	elif own:
		own.held_by_local_arm = false  # The server's release takes over (prediction).
		_own_from_station = null
		_holding = false
	if ship:  # Server: the deploy is over.
		ship.freeze = false
		ship.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		_place_ship()
		# Off the arm at LAUNCH_SPEED relative to the station, which may be
		# moving (on rails, 2,257 m/s): from rest the ship was left behind.
		var station := _station()
		var station_velocity := station.motion_velocity() if station else Vector3.ZERO
		ship.linear_velocity = station_velocity - ship.global_transform.basis.z.normalized() * LAUNCH_SPEED
		if station:
			ship.left_arm_at = station.global_transform.orthonormalized().affine_inverse() \
					* ship.global_transform.orthonormalized()
		ship = null
		Log.detail(Log.Category.SHIPS, ["Finish deploy animation"])
	if ticks < deploy_ticks() + return_ticks():
		_pose("return", (ticks - deploy_ticks()) * tick_seconds)
		return
	_pose("return", return_ticks() * tick_seconds)
	if own:
		own.held_by_local_arm = false  # Back home without a release: the server's states take over.
	_own_from_station = null
	_holding = false
	deploy_start_tick = -1
	_ship_name = ""
	is_ready = true


func deploy_ticks() -> float:
	return $AnimationPlayer.get_animation("deploy").length / NetworkTime.ticktime


func return_ticks() -> float:
	return $AnimationPlayer.get_animation("return").length / NetworkTime.ticktime


## The arm as [param animation] has it [param seconds] in.
func _pose(animation: StringName, seconds: float) -> void:
	var player: AnimationPlayer = $AnimationPlayer
	if player.assigned_animation != animation:
		player.play(animation)
		player.pause()
	player.seek(seconds, true)


## Server: the ship at the arm's spawn point. Position and rotation only: the
## bays sit under scaled nodes (a spawn point's global scale is 0.81), which
## would shrink the ship and its thrust.
func _place_ship() -> void:
	if ship:
		ship.place(_spawn_transform())  # In Jolt too, not at the next physics frame.


## Server: where the held ship is after [param tick]: at its spawn point, on a
## station on rails where the station is after that tick (OrbitRails), whether or
## not the rails have moved the station yet this tick.
func _held_transform_after(tick: int) -> Transform3D:
	var spawn := _spawn_transform()
	var station := _station()
	if station == null or not station.on_rails():
		return spawn
	var from_station := station.global_transform.orthonormalized().affine_inverse() * spawn
	return _station_after(tick) * from_station


## Where the station is after this machine's [param tick]: on rails, from the
## clock (on the pilot's client at its predicted tick, OrbitRails.tick_here),
## whether or not the rails have moved it yet this tick; else where it is.
func _station_after(tick: int) -> Transform3D:
	var station := _station()
	if station == null:
		return Transform3D.IDENTITY
	var rails := station.get_component(OrbitRails) as OrbitRails
	if rails == null or not rails.is_active():
		return station.global_transform.orthonormalized()
	return rails.transform_after(rails.tick_here(tick))


## Client: puts our own frozen ship at [param at] and notes where that is on
## the station, for the ticks to carry it along.
func _place_own(own: Ship, at: Transform3D) -> void:
	own.place(at)
	var station := _station()
	if station:
		_own_from_station = station.global_transform.orthonormalized().affine_inverse() * at


func _spawn_transform() -> Transform3D:
	var at: Transform3D = $"loading/loadingexternder/extender-rotating/spawn_point".global_transform
	return Transform3D(at.basis.orthonormalized(), at.origin)


## Client: the launching ship, if it has spawned here and this client predicts
## it (our player is its pilot), else null.
func _own_ship_here() -> Ship:
	if _ship_name.is_empty():
		return null
	var system := System.find_for(self)
	var found := system.get_node_or_null(NodePath("ships/" + _ship_name)) as Ship if system else null
	return found if found and found.is_predicted_here() else null


## The turning section the arm is on, or null.
func _section() -> RotatingSection:
	var n := get_parent()
	while n and not n is Ship:
		if n is RotatingSection:
			return n
		n = n.get_parent()
	return null


func _station() -> Ship:
	var n := get_parent()
	while n and not n is Ship:
		n = n.get_parent()
	return n as Ship
