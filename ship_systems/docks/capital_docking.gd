class_name CapitalDocking
extends SpaceObjectComponent
## Lets a capital ship dock at a station's CapitalDock. Where it sits on the
## ship is the ship's docking port, its -Z out of the port (the nose, for a ship
## that docks nose first).
##
## Cleared by deck control as any ship is, the ship flies in lined up and slow;
## when its hull touches the dock (DockingPolicy.check_bays) it is held: drawn in
## until its port meets the dock's, its engines off, moving with the station. It
## stays in the world. While docked it is repaired with the station's parts
## (RepairParts), and its crew and the
## station's may cross (request_crossing). Leaving (request_departure) brings its
## crew back, backs it out CLEAR_DISTANCE and gives it its engines again.
##
## Held is frozen, not asleep: Babylon 5 moves 37.6 m a tick and the ship with
## it, so its place is set every tick, from the tick, as a vortex ride's is
## (Ship.hold_on). The server and the pilot's client both work it out from the
## state below, so the pilot sees it at the station with no lag; other clients
## draw it from snapshots.
##
## Players only for now: NPCs get no order to dock a capital ship.
##
## Saves keep only where the ship is; one at a dock when its world is built is
## held there again (DockingPolicy.hold_at_docks), its crew ashore staying there.

## How far off the dock's axis the ship may point, in degrees.
const MAX_ANGLE_DEG := 15.0
## How far to the side of the dock's axis its port may be, in metres: the dock's
## own radius (capital_dock.tscn). Without it a hull sliding past touched the
## dock with its flank and was dragged sideways into place (2026-12-21).
const MAX_ASIDE := 40.0
## Drawn in no faster than this (m/s), and over at least this many ticks.
const DRAW_SPEED := 10.0
const DRAW_TICKS := 180
## Backing out: the speed (m/s) and how many ticks it takes to reach it.
const LEAVE_SPEED := 10.0
const LEAVE_EASE_TICKS := 120
## Backed out this far (m), it has its engines again. Room to turn: a ship
## without reverse thrust flips to brake.
const CLEAR_DISTANCE := 100.0
const REPAIR_TICKS := 60

## Everything below, for clients, is get_state: empty when not docked.
var _station_id := 0
var _dock_on_station := Transform3D()  # CapitalDock.on_station.
var _caught := Transform3D()  # The ship in the dock's frame when it touched.
var _since := 0  # The server tick it was caught at.
var _leaving := -1  # The server tick it began to leave, or -1.

var _station: WeakRef
var _dock: WeakRef  # Server only.
var _holding := false  # Whether this machine holds the ship now.
## Server: the ship's crew who crossed to the station: pilot ID -> where they
## sat (path from the ship; empty: a passenger).
var _ashore := {}
var _told := ""  # Server: the last refusal its players were told.


func get_state() -> Variant:
	return [_station_id, _dock_on_station, _caught, _since, _leaving] if _station_id else []


func apply_state(state: Variant) -> void:
	if not state is Array:
		return
	if state.size() != 5:
		_station_id = 0
		return
	_station_id = state[0]
	_dock_on_station = state[1]
	_caught = state[2]
	_since = state[3]
	_leaving = state[4]


## Whether it is docked, from touching the dock until it is clear of it again.
func is_docked() -> bool:
	return _station_id != 0


## Server: whether [param dock] holds it.
func holds_to(dock: CapitalDock) -> bool:
	return is_docked() and _dock != null and _dock.get_ref() == dock


## Whether it is on its way out: no more crossing.
func is_leaving() -> bool:
	return is_docked() and _leaving >= 0


## The station it is docked at, or null (none, or this client doesn't know it).
func station() -> Ship:
	if not is_docked():
		return null
	var known: Ship = _station.get_ref() if _station else null
	if known and known.ship_id == _station_id and known.is_inside_tree() and not known.is_queued_for_deletion():
		return known
	var system := System.find_for(self)
	for s in system.get_ships() if system else []:
		if s.ship_id == _station_id and not s.is_queued_for_deletion():
			_station = weakref(s)
			return s
	return null


## Whether [param a] and [param b] are docked together: what trade and other
## services between a ship and a station ask.
static func joined(a: Ship, b: Ship) -> bool:
	return of_pair(a, b) != null


## The docking that joins [param a] and [param b], either way round, or null.
static func of_pair(a: Ship, b: Ship) -> CapitalDocking:
	for pair: Array in [[a, b], [b, a]]:
		var ship: Ship = pair[0]
		var docking := ship.docking if ship else null
		if docking and docking.is_docked() and docking.station() == pair[1]:
			return docking
	return null


# Docking (server) -----------------------------------------------------------

## Degrees between the way the port faces and straight into [param dock].
func angle_to(dock: CapitalDock) -> float:
	return rad_to_deg((-global_basis.z).angle_to(-dock.out()))


## Metres its port is to the side of the line straight out of [param dock].
func aside_of(dock: CapitalDock) -> float:
	var port := dock.global_transform.orthonormalized().affine_inverse() * global_position
	return Vector2(port.x, port.y).length()


## The ship touches [param dock] and may dock there (DockingPolicy.refusal):
## held from server tick [param tick].
func dock_at(dock: CapitalDock, tick: int) -> void:
	var ship := object as Ship
	var at := dock.station()
	_station_id = at.ship_id
	_station = weakref(at)
	_dock = weakref(dock)
	ship.damage_log = DamageLog.new()  # Mended here: old damage earns nothing (KillPay).
	_dock_on_station = dock.on_station()
	_caught = dock.global_transform.orthonormalized().affine_inverse() * ship.global_transform.orthonormalized()
	_since = tick
	_leaving = -1
	_ashore.clear()
	_told = ""
	Log.log([ship.name, " docked at ", at.name, " ", dock.name], Log.MessageType.INFO)


## Tells the players aboard why the dock they touch won't take them, once a reason.
func tell_refusal(at: Ship, why: String) -> void:
	if why == _told:
		return
	_told = why
	Log.log([object.name, " touches a dock of ", at.name, " but can't dock: ", why], Log.MessageType.INFO)
	(object as Ship).comms.tell("%s dock: %s" % [at.name, why])


## Its crew come back and it backs out. Returns why not ("" when it leaves).
func depart() -> String:
	if not is_docked():
		return "not docked"
	if is_leaving():
		return "leaving already"
	var ship := object as Ship
	var at := station()
	for c in at.get_crew() if at else []:
		if _ashore.has(c.pilot_id):
			var seat: NodePath = _ashore[c.pilot_id]
			var back := _move(c, at, ship)
			var console := ship.get_node_or_null(seat) as Console if back and not seat.is_empty() else null
			if console:
				console.take(back)
	_ashore.clear()
	_leaving = NetworkTime.tick
	Log.log([ship.name, " leaves ", at.name if at else "its dock"], Log.MessageType.INFO)
	if ship.galaxy and at:
		ship.galaxy.happenings.ship_launched.emit(ship.ship_id, at.ship_id)
	return ""


## The ship's pilot asks to leave. Who asks comes from the connection.
@rpc("any_peer", "call_local", "reliable")
func request_departure() -> void:
	if not multiplayer.is_server():
		return
	var asker := sender_character()
	if asker == null or DockingPolicy.piloted_by(asker) != object:
		return
	var why := depart()
	if why:
		Log.log([asker.name, " asks to leave dock: ", why], Log.MessageType.WARNING)


## A player aboard the ship or its station asks to cross to the other. Who asks,
## and so which way they go, comes from the connection and where they are.
@rpc("any_peer", "call_local", "reliable")
func request_crossing() -> void:
	if not multiplayer.is_server():
		return
	var asker := sender_character()
	if asker == null:
		return
	var why := cross(asker)
	if why:
		Log.log([asker.name, " can't cross: ", why], Log.MessageType.WARNING)


## Moves [param character] between the ship and its station. Returns why not
## ("" when they crossed).
func cross(character: Character) -> String:
	var ship := object as Ship
	var at := station()
	if at == null or is_leaving():
		return "not docked"
	var from := character.current_ship
	if from != ship and from != at:
		return "not aboard"
	var to := at if from == ship else ship
	var crew := to.get_node("Crew")
	if crew.get_child_count() >= crew.max_crew:
		return "no room aboard %s" % to.name
	if from == ship:
		var console := character.current_console
		_ashore[character.pilot_id] = ship.get_path_to(console) if console else NodePath()
	else:
		_ashore.erase(character.pilot_id)
	_move(character, from, to)
	return ""


## Crew only ever arrive through a ship's spawner (Ship.spawn_crew), so the one
## who crosses is a new character with the same pilot ID, as at a launch. The
## new one, or null when there is no room: they then stay where they are.
static func _move(character: Character, from: Ship, to: Ship) -> Character:
	var crew := to.get_node("Crew")
	if crew.get_child_count() >= crew.max_crew:
		return null
	var peer := character.multiplayer_id
	var here := character.is_player() and character.player_connected and (peer == from.multiplayer.get_unique_id()
			or peer in from.multiplayer.get_peers())
	from.get_node("Crew").remove_passenger(character)
	if here:
		from.crew.hide_passenger_hud(peer)
	var moved := to.spawn_crew(character.serialize())
	character.queue_free()
	if moved and to.galaxy:
		to.galaxy.saver.note(moved, &"dock", to)  # Players only: aboard there after a crash.
	return moved


# Held -----------------------------------------------------------------------

## Each tick, from the ship's own (Ship._rollback_tick), on the server and the
## pilot's client: puts the ship where the dock has it after [param tick], or after the
## long step that starts then (Ship.step_ticks).
func hold(tick: int) -> void:
	var server := not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
	if not is_docked():
		_let_go(server)
		return
	if not server and not object.is_predicted_here():
		_let_go(false)  # Drawn from snapshots here.
		return
	var ship := object as Ship
	var at := station()
	if at == null:
		if server:  # The station is gone: free, still moving as it did.
			var velocity := ship.motion_velocity()
			_ashore.clear()
			_station_id = 0
			_let_go(true, velocity)
		return
	var rails := at.get_component(OrbitRails) as OrbitRails
	var riding := rails != null and rails.is_active()
	var t := rails.tick_here(tick) if riding else float(tick)
	if is_leaving() and left_by(t - _leaving) >= CLEAR_DISTANCE:
		if server:
			_station_id = 0
			_let_go(true, at.motion_velocity() + _way_out(at) * LEAVE_SPEED)
			Log.log([ship.name, " is clear of ", at.name], Log.MessageType.INFO)
			return
		if _holding and not ship.freeze:
			_station_id = 0  # The server let it go (ShipReconciler.reconcile): the pilot has it.
			_let_go(false)
			return
	_holding = true
	ship.held_by_local_arm = not server
	var frame := rails.transform_after(t + ship.step_ticks - 1) if riding else at.global_transform.orthonormalized()
	var velocity := at.motion_velocity()
	if is_leaving():
		velocity += _way_out(at) * LEAVE_SPEED * clampf((t - _leaving) / LEAVE_EASE_TICKS, 0.0, 1.0)
	ship.hold_on(frame * _dock_on_station * in_dock(t + ship.step_ticks), velocity)
	if server:
		_serve(tick)


## The ship in the dock's frame at server tick [param t]: from where it was
## caught, drawn in and turned until its port meets the dock's face to face
## (keeping its roll), then, leaving, straight back out.
func in_dock(t: float) -> Transform3D:
	var port := object.global_transform.orthonormalized().affine_inverse() * global_transform.orthonormalized()
	var caught_port := _caught * port
	var ticks := maxf(DRAW_TICKS, caught_port.origin.length() / DRAW_SPEED / NetworkTime.ticktime)
	var share := smoothstep(0.0, 1.0, clampf((t - _since) / ticks, 0.0, 1.0))
	var turn := Quaternion.IDENTITY.slerp(Quaternion(-caught_port.basis.z.normalized(), Vector3.BACK), share)
	var basis := (Basis(turn) * _caught.basis).orthonormalized()
	var port_at := caught_port.origin * (1.0 - share)
	if is_leaving():
		port_at += Vector3.FORWARD * left_by(t - _leaving)
	return Transform3D(basis, port_at - basis * port.origin)


## How far (m) a leaving ship has backed out after [param ticks]: speeding up
## evenly to LEAVE_SPEED, then at it.
static func left_by(ticks: float) -> float:
	var t := maxf(ticks, 0.0) * NetworkTime.ticktime
	var ease_time := LEAVE_EASE_TICKS * NetworkTime.ticktime
	if t < ease_time:
		return LEAVE_SPEED * t * t / (2.0 * ease_time)
	return LEAVE_SPEED * (t - ease_time / 2.0)


## Out of the dock, in system space.
func _way_out(at: Ship) -> Vector3:
	return -(at.global_transform.orthonormalized().basis * _dock_on_station.basis).z


## This machine no longer holds the ship. The [param server] sets it flying at
## [param velocity]; a client leaves it to the server's states.
func _let_go(server: bool, velocity := Vector3.ZERO) -> void:
	if not _holding:
		return
	_holding = false
	var ship := object as Ship
	ship.held_by_local_arm = false
	if server:
		ship.freeze = false
		ship.linear_velocity = velocity
		ship.angular_velocity = Vector3.ZERO


## Server: what the station does for it while docked.
func _serve(tick: int) -> void:
	if is_leaving():
		return
	var ship := object as Ship
	for c in ship.get_crew():
		if not c.is_player() and c.ai_pilot and c.ai_pilot.has_orders() and DockingPolicy.piloted_by(c) == ship:
			depart()  # An NPC took the helm and is sent somewhere: it leaves first.
			return
	var dock: CapitalDock = _dock.get_ref() if _dock else null
	if dock == null or not System.falls_due(tick, REPAIR_TICKS, ship.step_ticks):
		return
	var share := dock.repair_per_second * REPAIR_TICKS * NetworkTime.ticktime
	var hull := mini(ship.max_health, ship.health + ceili(ship.max_health * share))
	var points := PackedFloat32Array()
	var mended := PackedFloat32Array()
	var maxima := PackedFloat32Array()
	for system in ship.system_healths:
		points.append(system.points)
		mended.append(minf(system.max_points, system.points + system.max_points * share))
		maxima.append(system.max_points)
	if hull == ship.health and mended == points:
		return  # Whole.
	var station := dock.station()
	var parts := RepairParts.needed(station, ship.max_health,
			RepairParts.damage(ship.health, ship.max_health, points, maxima),
			RepairParts.damage(hull, ship.max_health, mended, maxima))
	if parts < 0:
		return  # It waits for parts.
	RepairParts.use(station, parts)
	ship.health = hull
	for i in ship.system_healths.size():
		ship.system_healths[i].points = mended[i]
