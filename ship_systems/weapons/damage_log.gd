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
	var dealt := 0.0

## All the hull it lost, whoever did it.
var total := 0.0
## Damage by those who took it for a hostile when they hit it; the rest is only in total.
var parts: Dictionary[String, Part] = {}


## [param shot] is about to hit [param target] for [param damage]. Only the hull it
## still has counts. A disguised ship isn't known to be hostile (Transponder), so
## hitting one before its cover is blown is nobody's part (owner).
func note(shot: Shot, target: Ship, damage: float) -> void:
	var dealt := minf(damage, target.health)
	if dealt <= 0.0:
		return
	total += dealt
	if shot.side == null or not Hostility.hostile(shot.side, target.faction_to(shot.side)):
		return
	var key := "%d:%d" % [shot.player_id, shot.side.top_faction.faction_id]
	if not parts.has(key):
		var part := Part.new()
		part.player_id = shot.player_id
		part.side = shot.side.top_faction
		parts[key] = part
	parts[key].dealt += dealt
