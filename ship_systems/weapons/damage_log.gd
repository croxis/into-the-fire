class_name DamageLog
extends RefCounted
## Server: who took how much of a ship's hull (Ship.damage_log), so that whoever
## destroys it is paid by the damage they did (KillPay, #76). Kept with the ship: it
## follows it through a jump (ZoneTransfer), and docking starts it afresh.
## Not saved: after a restart only new damage counts.

## One pilot's or gunner's damage, as one side.
class Part:
	var player_id := 0  # 0: an NPC's.
	var side: Faction
	var faction: Faction  # Their own, in that side: whose merit it earns (Merit).
	var dealt := 0.0

## All the hull it lost, whoever did it.
var total := 0.0
## Damage by those who took it for a hostile when they hit it; the rest is only in total.
var parts: Dictionary[String, Part] = {}
## Everyone's damage, friend or foe, for the server's log (report): who, in words -> how much.
var by: Dictionary[String, float] = {}
## Ships of another side that hit it, by ID -> the tick of the last hit (struck). A client has those
## it is told of (Guns.announce_attacker), until its ship jumps.
var _hits: Dictionary[int, int] = {}

## How long a ship may fight back at one that hit it (a minute).
const FIGHTS_BACK_TICKS := 3600


## [param shot] hit [param target], hurt or not: its crew may fight back (Hostility.hostile_to).
## A stray shot of its own side starts no fight, nor one fired before peace was known (FactionScores): false.
func struck(shot: Shot, target: Ship) -> bool:
	if shot.shooter_id == 0 or (shot.side and target.faction and shot.side.top_faction == target.faction.top_faction):
		return false
	if FactionScores.is_of_old_war(shot.side, target.faction, shot.fire_tick):
		return false
	hit_by(shot.shooter_id)
	return true


## The ship with [param shooter_id] hit it now.
func hit_by(shooter_id: int) -> void:
	for id: int in _hits.keys():
		if not was_hit_by(id):
			_hits.erase(id)
	_hits[shooter_id] = NetworkTime.tick


## Whether the ship with [param id] hit it within FIGHTS_BACK_TICKS.
func was_hit_by(id: int) -> bool:
	return _hits.has(id) and NetworkTime.tick - _hits[id] <= FIGHTS_BACK_TICKS


## The tick the ship with [param id] last hit it, one it has (was_hit_by).
func tick_of_hit(id: int) -> int:
	return _hits[id]


## [param shot] is about to hit [param target] for [param damage]. Only the hull it
## still has counts. A disguised ship isn't known to be hostile (Transponder), so
## hitting one before its cover is blown is nobody's part (owner).
func note(shot: Shot, target: Ship, damage: float) -> void:
	var dealt := minf(damage, target.health)
	if dealt <= 0.0:
		return
	total += dealt
	var who := _who_fired(shot)
	by[who] = by.get(who, 0.0) + dealt
	if shot.side == null or not Hostility.hostile(shot.side, target.faction_to(shot.side), target):
		return
	var key := "%d:%d" % [shot.player_id, shot.side.top_faction.faction_id]
	if not parts.has(key):
		var part := Part.new()
		part.player_id = shot.player_id
		part.side = shot.side.top_faction
		parts[key] = part
	parts[key].faction = shot.side
	parts[key].dealt += dealt


## Who did how much damage, in words, most first; "" for none.
func report() -> String:
	var names := by.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return by[a] > by[b])
	return ", ".join(names.map(func(who: String) -> String: return "%.0f by %s" % [by[who], who]))


## "Bob (player) in Aurora Starfury #12 (Earthforce)": as they were when they fired, without
## the ship if it is gone.
static func _who_fired(shot: Shot) -> String:
	var who := String(shot.pilot_name) if shot.pilot_name else "someone"
	if shot.player_id != 0:
		who += " (player)"
	if shot.shooter and is_instance_valid(shot.shooter):
		who += " in %s #%d" % [shot.shooter.name, shot.shooter.ship_id]
	return who + (" (%s)" % shot.side.resource_name if shot.side else "")
