class_name GunAim
extends RefCounted
## Aiming fixed-speed shots: where to point the guns to hit a moving ship, and
## whether the way there is clear. For NPC pilots, turrets and the HUD's lead
## indicator.


## Where to aim from [param from] (moving at [param from_velocity]) to hit a
## target at [param at] moving at [param velocity] with bolts of [param speed]
## m/s that carry the shooter's velocity: the target's position when a bolt
## meets it. Where no bolt can catch it, its position now.
static func lead_point(from: Vector3, from_velocity: Vector3, at: Vector3, velocity: Vector3,
		speed: float) -> Vector3:
	if speed <= 0.0:
		return at
	var r := at - from
	var v := velocity - from_velocity  # The bolt carries the shooter's velocity.
	# |r + v t| = speed t: (v.v - s²) t² + 2 (r.v) t + r.r = 0, smallest t > 0.
	var qa := v.dot(v) - speed * speed
	var qb := 2.0 * r.dot(v)
	var qc := r.dot(r)
	var t := -1.0
	if absf(qa) < 0.000001:
		t = -qc / qb if absf(qb) > 0.000001 else -1.0
	else:
		var disc := qb * qb - 4.0 * qa * qc
		if disc >= 0.0:
			var root := sqrt(disc)
			var t1 := (-qb - root) / (2.0 * qa)
			var t2 := (-qb + root) / (2.0 * qa)
			t = minf(t1, t2) if minf(t1, t2) > 0.0 else maxf(t1, t2)
	if t <= 0.0:
		return at
	return from + r + v * t


## {"axis": the direction [param ship]'s guns fire (unit, system space; +z of
## its Gun nodes), "speed": their bolt speed} from its Guns node, or speed 0
## when it has none.
static func gun_axis(ship: Ship) -> Dictionary:
	var guns := ship.get_node_or_null("Guns")
	var axis := Vector3.ZERO
	var speed := 0.0
	var count := 0
	if guns:
		for g in guns.get_children():
			if g is Gun:
				axis += g.global_basis.z.normalized()
				speed += g.speed
				count += 1
	if count == 0:
		return {"axis": -ship.global_basis.z.normalized(), "speed": 0.0}
	return {"axis": axis.normalized(), "speed": speed / count}


## Whether the first hull along [param axis] from [param ship], out to
## [param distance], is [param enemy]'s or none: bolts hit anything, friend or
## not, so it holds fire rather than shoot through one. Tested as shots are,
## each hull near the line in its own frame (ShotField.first_hull_along): a ray
## in the system's space missed hulls far from the origin, so NPCs fired
## through friends beside Babylon 5 in Ran (a bounding sphere was too coarse:
## Babylon 5's covers kilometres round a fighter just launched from it).
static func line_clear(ship: Ship, enemy: Ship, axis: Vector3, distance: float,
		from := Vector3.INF) -> bool:
	var system := System.find_for(ship)
	if system == null:
		return true
	# From [param from] when given (a turret's guns), else the ship's centre (its own guns: guns_clear).
	var start := from if from.is_finite() else ship.global_position
	var end := start + axis * distance
	var near := system.shots.ships_near_line(start, end, ship)
	if near.all(func(pair: Array) -> bool: return pair[0] == enemy):
		return true  # Only the enemy near the line: hit or not, nothing else is.
	var struck := system.shots.first_hull_along(start, end, near)
	return struck == null or struck == enemy


## Whether line_clear holds for each of [param ship]'s guns that still works, along that
## gun's own line: they fire together, so one with a friend before it holds them all. From the
## ship's centre alone, friends within 80 m were hit that the centre's line just passed
## (found 2026-12-31). A line has no width: one who flies close to it, or into it after the shot, is still hit
## (owner, 2026-12-31: friendly fire stays possible).
static func guns_clear(ship: Ship, enemy: Ship, distance: float) -> bool:
	var system := System.find_for(ship)
	if system == null:
		return true
	var starts: Array[Vector3] = []
	var ends: Array[Vector3] = []
	var centre := ship.global_position
	var ahead := centre + (gun_axis(ship).axis as Vector3) * distance
	var aside := 0.0
	for gun in ship.guns.get_children():
		if gun is Gun and SystemHealth.efficiency_of(gun) > 0.0:
			var from: Vector3 = gun.global_position
			var to: Vector3 = from + gun.global_basis.z.normalized() * distance
			starts.append(from)
			ends.append(to)
			aside = maxf(aside, maxf(from.distance_to(centre), to.distance_to(ahead)))
	# The ships near any of the lines, looked for once: that is what costs.
	var near := system.shots.ships_near_line(centre, ahead, ship, aside)
	if near.all(func(pair: Array) -> bool: return pair[0] == enemy):
		return true
	for i in starts.size():
		var struck := system.shots.first_hull_along(starts[i], ends[i], near)
		if struck != null and struck != enemy:
			return false
	return true


## How far [param enemy]'s hull reaches from its origin, for standing off and
## firing: a station's or capital's (Babylon 5 is kilometres long; PvE Raiders
## attack it, owner 2026-12-07), so a fighter keeps GunFight.STANDOFF from its hull, not
## its middle; 0 for small craft, whose standoff is from their origin.
static func reach_of(enemy: Ship) -> float:
	return enemy.visual_radius() if enemy.is_station or enemy.is_capital else 0.0
