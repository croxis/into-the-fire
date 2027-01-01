class_name ShotField
extends RefCounted
## The shots flying in one star system (System.shots). Stepped once per tick
## after the system's physics step (ZoneStepper -> System.after_step), so the
## hulls are where this tick put them: at the next tick, which is the tick
## step() and record_history() are given. On the server each shot's stretch of
## path this tick is checked against them, and a hit does damage
## (Ship.take_shot); clients only draw shots (a Bolt each, on machines that
## render).

const BoltScene := preload("res://ship_systems/weapons/effects/bolt/Bolt.tscn")
## The furthest back a shot is checked by default (250 ms): favouring the
## shooter past this would let a target be hit long after it reached cover on
## its own screen. A server sets its own (--max-rewind, max_rewind_ticks).
const DEFAULT_REWIND_TICKS := 15

var _system: System
var _hits_allowed: bool
## This server's rewind cap, in ticks (Galaxy sets it from --max-rewind).
var max_rewind_ticks := DEFAULT_REWIND_TICKS
## Server: [param shot] hit [param target] at [param at] this tick.
signal hit(shot: Shot, target: Ship, at: Vector3)

var _shots: Array[Shot] = []
var _probe: HullProbe  # Server: tests hulls in their own frames (made when first needed).
## Server: HullProbe for sight lines (first_hull_along), apart from _probe so a
## pilot's check between steps never leaves the shots' probe a stale hull.
var _sight_probe: HullProbe
var _steps := 0  # Physics steps seen (record_history): when hulls may have moved.
## Server: each ship's rewound poses this tick, [then_from, then_to], by
## "ship id:rewind ticks" (_rewound_pair); cleared when the tick changes.
var _rewound := {}
var _rewound_tick := -1
var _bolts: Dictionary[Shot, Node3D] = {}
## Server: ship's instance id -> {tick: global transform}, the last
## _history_ticks() ticks. Keyed by id: a ship destroyed in a fight is freed,
## and a freed object can't even be erased from a dictionary typed by Ship.
var _history: Dictionary[int, Dictionary] = {}
## Where the last hit _hit found struck (on the target as it is now).
var _last_hit_at := Vector3.ZERO
var _step_ticks := 1  # How many ticks the last step covered (System.step_ticks).
## Server: the ships as this step found them, where each is and how far it reaches
## (visual_radius): worked out once for all its shots. Asking the system again for every
## shot was a fifth of what a battle's hit checks cost (2026-12-27).
var _ships: Array[Ship] = []
var _places: Array[Vector3] = []
var _reaches: Array[float] = []
## The same places [param rewind_ticks] back, for joined players' shots: by those ticks (_places_back).
var _rewound_places: Dictionary[int, Array] = {}
var _tick_seconds := 0.0  # NetworkTime.ticktime, which is worked out at each asking.
## Added to the first, cheap skip (_hull_hit), for rounding: 30 micrometres at Babylon 5.
const SKIP_MARGIN := 1.0
## Counted since the last report (report).
var _fired := 0
var _hits := 0


## Ticks back to check a remote player's shot fired at server tick
## [param server_tick], from their input for client tick [param input_tick],
## made while they showed other ships [param view_ticks] behind it: from now
## to the server tick they were looking at, 0 to max_rewind_ticks.
func rewind_for(server_tick: int, input_tick: int, view_ticks: int) -> int:
	return clampi(server_tick - (input_tick - view_ticks), 0, max_rewind_ticks)


## [param ms] milliseconds as whole netcode ticks.
static func ticks_for_ms(ms: float) -> int:
	return roundi(ms / 1000.0 / NetworkTime.ticktime)


## Ticks of ship transforms kept (server): the cap and the two ticks a
## rewound stretch of path spans.
func _history_ticks() -> int:
	return maxi(max_rewind_ticks + 2, _step_ticks + 1)


## Server, after each physics step: where every ship in the system is at
## [param tick], for rewound checks. [param ticks]: how many the step covered.
func record_history(tick: int, ticks := 1) -> void:
	_step_ticks = ticks
	_steps += 1
	if _system.multiplayer.has_multiplayer_peer() and not _system.multiplayer.is_server():
		return
	for ship in _system.get_ships():
		var h: Dictionary = _history.get_or_add(ship.get_instance_id(), {})
		h[tick] = ship.global_transform
		for i in ticks:
			h.erase(tick - _history_ticks() - i)
	for id in _history.keys():
		var ship := instance_from_id(id) as Node
		if ship == null or not ship.is_inside_tree():
			_history.erase(id)


## Where [param ship] was at [param tick], or where it is now if that's not kept.
func _transform_at(ship: Ship, tick: int) -> Transform3D:
	var h: Dictionary = _history.get(ship.get_instance_id(), {})
	return h.get(tick, ship.global_transform)


## [param hits_allowed] false: this field never decides hits, even on a server.
func _init(system: System, hits_allowed := true) -> void:
	_system = system
	_hits_allowed = hits_allowed


func add(shot: Shot) -> void:
	_shots.append(shot)
	_fired += 1
	if DisplayServer.get_name() != "headless" and _system.has_node("bolts"):
		var bolt: Bolt = BoltScene.instantiate()
		bolt.shot = shot
		_system.get_node("bolts").add_child(bolt)
		_bolts[shot] = bolt


## The gun that fired [param shot] (its shooter's gun at Shot.gun_index), or null.
static func _gun_of(shot: Shot) -> Gun:
	if shot.shooter == null or not is_instance_valid(shot.shooter):
		return null
	var guns := shot.shooter.guns.list()  # At any depth (a turret's), as Gun.fire_at numbers them.
	if shot.gun_index < 0 or shot.gun_index >= guns.size():
		return null
	return guns[shot.gun_index]


## "N fired, M hits" since the last report, or "" if nothing fired (System
## logs it every 5 s).
func report() -> String:
	if _fired == 0 and _hits == 0:
		return ""
	var line := "%d fired, %d hits" % [_fired, _hits]
	_fired = 0
	_hits = 0
	return line


func count() -> int:
	return _shots.size()


func all() -> Array[Shot]:
	return _shots.duplicate()


## After the system's physics step that took the ships to [param tick] (the
## step of the [param ticks] ticks before it: System.after_step): hits (server), then
## shots past their lifetime.
func step(tick: int, ticks := 1) -> void:
	_step_ticks = ticks
	var decides := _hits_allowed and (not _system.multiplayer.has_multiplayer_peer() or _system.multiplayer.is_server())
	if decides and not _shots.is_empty():
		_list_ships()
	for shot in _shots.duplicate():
		if decides:
			var target := _hit(shot, tick)
			if target:
				if is_instance_valid(shot.shooter):
					Transponder.attacked(shot.shooter, target)
				target.take_shot(shot.damage_at(tick), shot, _last_hit_at)  # Where: its nearest system too.
				_hits += 1
				_remove(shot)
				show_hit(_last_hit_at)
				hit.emit(shot, target, _last_hit_at)
				if _system.multiplayer.has_multiplayer_peer():
					var told: Array[int] = []
					if shot.shooter and is_instance_valid(shot.shooter):
						told = shot.shooter.guns.announce_hit(shot, _last_hit_at)
					target.guns.announce_struck(_last_hit_at, told)
				continue
		if shot.expired_at(tick):
			_remove(shot)


func _list_ships() -> void:
	_tick_seconds = NetworkTime.ticktime
	_ships = _system.get_ships()
	_places.clear()
	_reaches.clear()
	_rewound_places.clear()
	for ship in _ships:
		_places.append(ship.global_transform.origin)
		_reaches.append(ship.visual_radius())


## Where this step's ships were [param back] ticks ago, as a shot with that rewind meets
## them at the end of its stretch to [param tick] (_rewound_pair).
func _places_back(tick: int, back: int) -> Array[Vector3]:
	if back <= 0:
		return _places
	if not _rewound_places.has(back):
		var places: Array[Vector3] = []
		for ship in _ships:
			places.append(_rewound_pair(ship, tick, back)[1].origin)
		_rewound_places[back] = places
	return _rewound_places[back]


## The ship [param shot] hits between the last step and [param tick], or null.
func _hit(shot: Shot, tick: int) -> Ship:
	var from := shot.position_after((maxi(shot.fire_tick, tick - _step_ticks) - shot.fire_tick) * _tick_seconds)
	var to := shot.position_after((tick - shot.fire_tick) * _tick_seconds)
	if from == to:
		return null
	return _hull_hit(shot, tick, from, to)


## Client: drops [param shooter]'s shot from gun [param gun] fired at
## [param tick] (a hit event names it so). False if there is none.
func remove_named(shooter: Ship, gun: int, tick: int) -> bool:
	for shot in _shots:
		if shot.shooter == shooter and shot.gun_index == gun and shot.fire_tick == tick:
			_remove(shot)
			return true
	return false


## A brief flash at [param at], on machines that render.
func show_hit(at: Vector3) -> void:
	if DisplayServer.get_name() == "headless" or not _system.has_node("bolts"):
		return
	var flash := HitFlash.new()
	_system.get_node("bolts").add_child(flash)
	flash.global_position = at


## Bytes of a struck event (encode_struck): where it hit (3 doubles).
const STRUCK_BYTES := 24


## A struck event: a ship was hit at [param at], for clients that know the
## target but not the shooter (they have no bolt to drop, only the flash).
static func encode_struck(at: Vector3) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(STRUCK_BYTES)
	b.encode_double(0, at.x)
	b.encode_double(8, at.y)
	b.encode_double(16, at.z)
	return b


## Where a struck event says the hit was, or null if [param bytes] isn't one.
static func decode_struck(bytes: Variant) -> Variant:
	if not bytes is PackedByteArray or (bytes as PackedByteArray).size() != STRUCK_BYTES:
		return null
	var b: PackedByteArray = bytes
	var at := Vector3(b.decode_double(0), b.decode_double(8), b.decode_double(16))
	if not at.is_finite():
		return null
	return at


## Of the peers that know a struck ship ([param knowers]), those not already
## told through its shooter ([param told]).
static func struck_only(knowers: Array, told: Array) -> Array[int]:
	var out: Array[int] = []
	for peer in knowers:
		if not peer in told:
			out.append(peer)
	return out


## Bytes of a hit event (encode_hit): gun index (u8), the shot's fire tick as
## the receiving client knows it (s32), where it hit (3 doubles).
const HIT_BYTES := 29


static func encode_hit(gun: int, tick: int, at: Vector3) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(HIT_BYTES)
	b[0] = gun
	b.encode_s32(1, tick)
	for i in 3:
		b.encode_double(5 + i * 8, at[i])
	return b


## {"gun", "tick", "position"} from [param bytes] (encode_hit), or null.
static func decode_hit(bytes: Variant) -> Variant:
	if not bytes is PackedByteArray or (bytes as PackedByteArray).size() != HIT_BYTES:
		return null
	var b: PackedByteArray = bytes
	var at := Vector3(b.decode_double(5), b.decode_double(13), b.decode_double(21))
	if not at.is_finite():
		return null
	return {"gun": b[0], "tick": b.decode_s32(1), "position": at}


## Bytes of a fire event (encode_fire): gun index (u8), fire tick (s32),
## origin (3 doubles: large world coordinates), velocity (3 float32).
const FIRE_BYTES := 41


## Server: a fire event for [param shot] from gun [param gun] of its ship.
static func encode_fire(gun: int, shot: Shot) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(FIRE_BYTES)
	b[0] = gun
	b.encode_s32(1, shot.fire_tick)
	for i in 3:
		b.encode_double(5 + i * 8, shot.origin[i])
		b.encode_float(29 + i * 4, shot.velocity[i])
	return b


## Client: {"gun", "tick", "origin", "velocity"} from [param bytes]
## (encode_fire), or null when they aren't a fire event.
static func decode_fire(bytes: Variant) -> Variant:
	if not bytes is PackedByteArray or (bytes as PackedByteArray).size() != FIRE_BYTES:
		return null
	var b: PackedByteArray = bytes
	var origin := Vector3(b.decode_double(5), b.decode_double(13), b.decode_double(21))
	var velocity := Vector3(b.decode_float(29), b.decode_float(33), b.decode_float(37))
	if not origin.is_finite() or not velocity.is_finite():
		return null
	return {"gun": b[0], "tick": b.decode_s32(1), "origin": origin, "velocity": velocity}


## [param shot]'s hit from [param from] to [param to] (this tick's stretch):
## each of the step's ships near it (not its shooter) is tested alone, in its own frame
## (HullProbe: Jolt's single-precision broadphase missed hulls far from the
## origin), and the nearest hit along the stretch wins. A rewound shot meets
## each ship where it was [member Shot.rewind_ticks] back: the stretch is moved
## with the ship from then to now (then inverted, per end).
func _hull_hit(shot: Shot, tick: int, from: Vector3, to: Vector3) -> Ship:
	if _probe == null:
		_probe = HullProbe.new()
	var back := shot.rewind_ticks
	var bolt := shot.radius_after((tick - shot.fire_tick) * _tick_seconds)
	var best: Ship = null
	var best_fraction := INF
	var best_at := Vector3.ZERO
	var places := _places_back(tick, back)
	var length := from.distance_to(to)
	# Further than this past its reach from the stretch's end, a ship is out of the finer
	# check's reach too, wherever along the stretch it is nearest.
	var beyond := bolt + 2.0 * length + SKIP_MARGIN
	for i in places.size():
		var near := _reaches[i] + beyond
		if to.distance_squared_to(places[i]) > near * near:
			continue
		if not is_instance_valid(_ships[i]) or not _ships[i].is_inside_tree():
			continue  # Freed or taken out since the step began (a destroyed ship stays until the frame ends).
		var ship := _ships[i]
		if ship == shot.shooter:
			continue  # A bolt starts inside its own ship's reach.
		var now := ship.global_transform
		var then_from := now
		var then_to := now
		if _step_ticks > 1:  # It moved a long way in a long step.
			then_from = _transform_at(ship, tick - _step_ticks)
		if back > 0:
			var pair := _rewound_pair(ship, tick, back)
			then_from = pair[0]
			then_to = pair[1]
		var reach := _reaches[i] + bolt  # Hull and bolt.
		if Geometry3D.get_closest_point_to_segment(then_to.origin, from, to).distance_to(then_to.origin) \
				> reach + length:
			continue
		var a := then_from.affine_inverse() * from  # In the ship's own frame.
		var b := then_to.affine_inverse() * to
		var fraction := _probe.fraction(ship, a, b, bolt, tick)
		if fraction < best_fraction:
			best_fraction = fraction
			best = ship
			best_at = now * a.lerp(b, fraction)
	if best:
		_last_hit_at = best_at
	return best


## Server: the ships but [param skip] whose bounding spheres (visual_radius)
## the line from [param from] to [param to] passes through, or within [param aside] m of, nearest first by
## where it could first meet each: [ship, fraction (0 to 1)] pairs.
func ships_near_line(from: Vector3, to: Vector3, skip: Ship, aside := 0.0) -> Array:
	var length := maxf(from.distance_to(to), 1e-9)
	var out := []
	for ship in _system.get_ships():
		if ship == skip:
			continue
		var at := ship.global_position
		var radius := ship.visual_radius() + aside
		if Geometry3D.get_closest_point_to_segment(at, from, to).distance_to(at) > radius:
			continue
		out.append([ship, maxf((at - from).dot(to - from) / length - radius, 0.0) / length])
	out.sort_custom(func(x: Array, y: Array) -> bool: return x[1] < y[1])
	return out


## Server: the ship whose hull the line from [param from] to [param to] meets
## first, of [param near] (ships_near_line); null when it meets none. Each is
## tested alone in its own frame (HullProbe), as shots are: a ray in the
## system's space, slanted, missed hulls far from the origin (Jolt's broadphase
## is single precision; at Babylon 5 in Ran floats are 16 km apart). Only hulls:
## no other physics body stops it. Nearest first, so it stops once a hit is
## nearer than the next ship's sphere.
func first_hull_along(from: Vector3, to: Vector3, near: Array) -> Ship:
	if _sight_probe == null:
		_sight_probe = HullProbe.new()
	var best: Ship = null
	var best_fraction := INF
	for pair in near:
		if pair[1] > best_fraction:
			break
		var ship: Ship = pair[0]
		var to_ship := ship.global_transform.affine_inverse()
		var fraction := _sight_probe.fraction(ship, to_ship * from, to_ship * to, 0.0, _steps)
		if fraction < best_fraction:
			best_fraction = fraction
			best = ship
	return best


## [param ship] [param back] ticks ago, at the start and end of this tick's
## stretch, moved on with its body (_with_its_body): worked out once a tick
## for every shot with that rewind. Four Ephemeris times each, per shot and
## ship, held a server firing in Ran at 1 frame a second (2026-12-06).
func _rewound_pair(ship: Ship, tick: int, back: int) -> Array[Transform3D]:
	if tick != _rewound_tick:
		_rewound.clear()
		_rewound_tick = tick
	var key := "%d:%d" % [ship.get_instance_id(), back]
	if not _rewound.has(key):
		var pair: Array[Transform3D] = [
			_with_its_body(_transform_at(ship, tick - 1 - back), tick - 1 - back, tick - 1),
			_with_its_body(_transform_at(ship, tick - back), tick - back, tick)]
		_rewound[key] = pair
	return _rewound[key]


## A ship's [param then] transform at server tick [param then_tick] moved on
## with the body it moves with to [param now_tick]: its shooter saw it drawn
## relative to that body, as the body is now (FrameShift; star systems 2c). B5
## moves 37.6 m a tick: rewound in place, a ship beside it was missed by that
## times the rewind. Unchanged in a system without bodies.
func _with_its_body(then: Transform3D, then_tick: int, now_tick: int) -> Transform3D:
	var ephemeris := _system.ephemeris
	if ephemeris == null or not ephemeris.valid or then_tick == now_tick:
		return then
	var body := ephemeris.reference_body_at(then.origin, System.seconds_at(then_tick))
	then.origin += FrameShift.body_shift(ephemeris, body, then_tick, now_tick)
	return then


static func _ship_of(node: Object) -> Ship:
	var n := node as Node
	while n and not n is Ship:
		n = n.get_parent()
	return n as Ship


func _remove(shot: Shot) -> void:
	_shots.erase(shot)
	var bolt: Node3D = _bolts.get(shot)
	if bolt and is_instance_valid(bolt):
		bolt.queue_free()
	_bolts.erase(shot)
