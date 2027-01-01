class_name GunFight
extends RefCounted
## An NPC pilot fighting one ship (AiPilot.engage): it keeps its distance, its guns on
## where their bolts will meet the enemy, and fires when they would hit. It takes the helm
## over from what the pilot was flying, which waits and goes on afterwards.

## The distance it keeps from its target, how fast it closes
## or opens it (share of the gap per second), the farthest it fires from, and
## how close to the target a bolt must pass, at the target's range, to fire.
## Placeholders for gun tuning (owner's): a Starfury bolt is half its damage at
## 1.5 km.
const STANDOFF := 800.0
const CLOSING_RATE := 0.5
const FIRE_RANGE := 2000.0
const FIRE_MISS := 15.0
## The aim also corrects for how long it has been off (an integral of
## the aim error, capped; Steering.AIM_INTEGRAL_GAIN), cancelling a steady push that would
## hold it off target: the side thrusters matching the target's velocity also
## turn the ship a little (the Starfury's engines sit 1.3 m behind its centre). Only while
## less than AIM_INTEGRAL_WITHIN (rad) off: built up over the turn toward its target, it
## held a Raider fighter's nose 5 to 10 degrees wide for the next 20 s.
const AIM_INTEGRAL_MAX := 0.25
const AIM_INTEGRAL_WITHIN := 0.2
## Keeping apart from other small craft in a fight (owner, 2026-12-31: "a little more spacing"):
## the room between hulls it makes, m; how fast it moves aside for it at most, m/s; and how often
## it looks who is near (ticks), and how far (m).
const SPACING := 120.0
const SPACING_PUSH := 40.0
const NEAR_TICKS := 30
const NEAR_RANGE := 600.0

## Whether its aim was good enough to fire when it last steered.
var fires := false

var _target: WeakRef
var _aim_integral := Vector3.ZERO  # Aim error over time (ship-local turn axes).
var _near: Array[WeakRef] = []  # The small craft near it when it last looked, and the ticks to its next look.
var _near_in := 0


func _init(target_ship: Ship) -> void:
	_target = weakref(target_ship)


## The ship it fights, or null once that is gone.
func target() -> Ship:
	var t: Ship = _target.get_ref()
	return t if t and t.is_inside_tree() and not t.is_queued_for_deletion() else null


## [throttle, rotation throttle] for [param ship] against [param enemy] (target): round a
## hull in between (by [param detour], at up to [param cruise] m/s), else at it.
func steer(ship: Ship, enemy: Ship, detour: HullDetour, cruise: float) -> Array[Vector3]:
	# A hull between them: no shot through it, so round it first.
	var past := detour.corner(ship, enemy.global_position, true)
	# Told to wait beside a vortex its enemy is in or close to: in range, it fights from there.
	var in_range := detour.waits() and ship.global_position.distance_to(
			enemy.global_position) < FIRE_RANGE + GunAim.reach_of(enemy)
	return detour.steer(ship, past, cruise) if past.is_finite() and not in_range else _steer_at(ship, enemy, detour.ticks)


## The way to [param enemy] clear: match its velocity, close to (or open out to)
## STANDOFF, point the nose at the lead point and fire when on it. For the next [param ticks] ticks.
func _steer_at(ship: Ship, enemy: Ship, ticks: int) -> Array[Vector3]:
	var a := Steering.accelerations(ship)
	var to_enemy := enemy.global_position - ship.global_position
	var distance := to_enemy.length()
	var reach := GunAim.reach_of(enemy)
	var gap := distance - STANDOFF - reach
	var closing := clampf(gap * CLOSING_RATE, -Steering.CRUISE_SPEED, Steering.CRUISE_SPEED)
	# No faster in than it can still brake from to the target's speed by STANDOFF.
	if gap > 0.0:
		closing = minf(closing, sqrt(2.0 * a.reverse * Steering.BRAKE_MARGIN * gap))
	var wanted := enemy.linear_velocity + (to_enemy / maxf(distance, 0.01)) * closing
	wanted += _aside(ship, enemy, to_enemy / maxf(distance, 0.01), ticks)
	var change := wanted - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	var guns := GunAim.gun_axis(ship)
	var lead := GunAim.lead_point(ship.global_position, ship.linear_velocity, enemy.global_position,
			enemy.linear_velocity, guns.speed) - ship.global_position
	# The guns on the lead point, not the velocity change: turn_toward points the nose,
	# so it is given the lead turned by however far the guns sit off the nose.
	var nose := -ship.global_basis.z.normalized()
	var aim := lead
	var off := guns.axis.angle_to(nose) as float
	if off > 0.001 and off < PI - 0.001:
		aim = Quaternion(guns.axis, nose) * lead
	# The line of sight to the lead point turns at r x v / r² (v: the target's
	# velocity relative to ours).
	var los_spin := Vector3.ZERO
	if lead.length_squared() > 1.0:
		los_spin = lead.cross(enemy.linear_velocity - ship.linear_velocity) / lead.length_squared()
	var rotation := Steering.turn_toward(ship, to_local, aim, aim, los_spin)
	# The integral: how far off the nose has been, and for how long, on pitch and yaw.
	var want := (to_local * aim).normalized() if aim.length() > 0.01 else Vector3.FORWARD
	var aim_error := Vector3.FORWARD.cross(want)
	if aim_error.length() > 0.000001:
		aim_error = aim_error.normalized() * Vector3.FORWARD.angle_to(want)
	_aim_integral = (_aim_integral + Vector3(aim_error.x, aim_error.y, 0.0) * ticks / 60.0).clamp(
			-Vector3.ONE * AIM_INTEGRAL_MAX, Vector3.ONE * AIM_INTEGRAL_MAX) \
			if aim_error.length() < AIM_INTEGRAL_WITHIN else Vector3.ZERO
	rotation = (rotation + _aim_integral * (Steering.turn_gains(ship).integral as Vector3)).clamp(
			-Vector3.ONE, Vector3.ONE)
	if guns.speed > 0.0 and distance <= FIRE_RANGE + reach and lead.length() > 0.01:
		var miss: float = lead.length() * sin(guns.axis.angle_to(lead))
		fires = guns.axis.dot(lead) > 0.0 and miss <= FIRE_MISS \
				and GunAim.guns_clear(ship, enemy, distance)
	return [Steering.throttle_toward(to_local * change, a, Steering.RESPONSE), rotation]


## The velocity (m/s) that keeps [param ship] SPACING from other small craft while it fights
## [param enemy], which is [param way] from it: those after one ship all head for the same place.
## Only across its line to the enemy, as its distance from it is already kept, and aside is where one
## in its line of fire is out of it. Other enemies too: nobody is better off 20 m from one.
func _aside(ship: Ship, enemy: Ship, way: Vector3, ticks: int) -> Vector3:
	_near_in -= ticks
	if _near_in <= 0:
		_near_in = NEAR_TICKS
		_near.clear()
		for other in System.find_for(ship).get_ships():
			if other != ship and other != enemy and not other.is_station and not other.is_capital \
					and other.global_position.distance_to(ship.global_position) < NEAR_RANGE:
				_near.append(weakref(other))
	var push := Vector3.ZERO
	for near in _near:
		var other: Ship = near.get_ref()
		if other == null or not other.is_inside_tree():
			continue
		var from := ship.global_position - other.global_position
		var room := from.length() - ship.visual_radius() - other.visual_radius()
		if room >= SPACING:
			continue
		var side := from.slide(way)
		if side.length() < 1.0:  # One behind the other: one goes each way.
			side = way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT)
			if ship.ship_id > other.ship_id:
				side = -side
		push += side.normalized() * SPACING_PUSH * (1.0 - maxf(room, 0.0) / SPACING)
	return push.limit_length(SPACING_PUSH)
