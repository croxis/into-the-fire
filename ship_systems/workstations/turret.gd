class_name TurretCapability
extends ConsoleCapability
## A console's turret (owner, 2026-11-29: one console per turret; a turret
## fires only with a gunner). system: the Turret. It also makes its sibling
## WeaponsCapability fire the turret's guns.
##
## Each tick (Ship._rollback_tick, after the characters' input):
## - an NPC gunner (server) keeps a target, the nearest hostile its side sees
##   within RANGE that the turret can reach, turns toward where its bolts will
##   meet it, and wants to fire (npc_wants_fire) when on target with a clear
##   line; its trigger goes through its input record like a pilot's.
## - a player gunner turns it with their rotation controls (input_turn, set by
##   Character._apply_input) and fires with the trigger. Their own client turns
##   it too, from the same input, unreconciled: a lost input record leaves the
##   two slightly apart until turret aim prediction comes. Other clients don't
##   see it turn yet.

## How far a gunner engages (metres) and how close a bolt must pass the target
## to fire (metres at the target's range). Placeholders for the owner's tuning.
const RANGE := 4000.0
const FIRE_MISS := 20.0
## An NPC gunner looks for a target this often (ticks).
const THINK_TICKS := 60

## A player gunner's rates this tick: x traverse, y elevation, -1..1.
var input_turn := Vector2.ZERO

var _target: WeakRef = null
var _npc_fire := false


## The turret it drives, or null.
func turret() -> Turret:
	return system as Turret


## The turret's own camera (Turret.camera, set in the turret's scene), the view
## of a player gunning it; null when the turret has none.
func view_camera() -> Camera3D:
	var t := turret()
	return t.camera if t and "camera" in t else null


## Who sits at its console (the first), or null.
func gunner() -> Character:
	var console := get_parent() as Console
	return console.occupant if console else null


## Whether the NPC gunner wants to fire this tick.
func npc_wants_fire() -> bool:
	return _npc_fire


## The target the NPC gunner is engaging, or null.
func target() -> Ship:
	var t: Ship = _target.get_ref() if _target else null
	return t if t and t.is_inside_tree() and not t.is_queued_for_deletion() else null


## Each tick, from its ship: the gunner turns it (see the class description).
func _rollback_tick(dt: float, tick: int, _is_fresh: bool) -> void:
	_npc_fire = false
	var t := turret()
	var c := gunner()
	if t == null or c == null:
		return
	_bind_weapons()
	var serving := not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
	if c.is_player():
		if serving or c._plays_here():
			t.turn(input_turn, dt)
		return
	if not serving:
		return  # NPC gunners think on the server only.
	if tick % THINK_TICKS == 0 or target() == null:
		var chosen := pick_target(c, t)
		_target = weakref(chosen) if chosen else null
	var enemy := target()
	if enemy == null:
		return
	var ship := t.get_parent()
	while ship and not ship is Ship:
		ship = ship.get_parent()
	var own_velocity: Vector3 = (ship as Ship).linear_velocity if ship else Vector3.ZERO
	var speed := t.guns()[0].speed if not t.guns().is_empty() else 0.0
	var muzzle := t.gun_axis_origin()
	var lead := AiPilot.lead_point(muzzle, own_velocity, enemy.global_position,
			enemy.linear_velocity, speed)
	t.aim_at(lead, dt)
	var to_lead := lead - t.gun_axis_origin()
	var axis := t.gun_axis()
	if to_lead.length() > RANGE or axis.dot(to_lead) <= 0.0 or not t.can_reach(lead):
		return
	var miss := to_lead.length() * sin(axis.angle_to(to_lead))
	_npc_fire = miss <= FIRE_MISS and AiPilot.line_clear(ship as Ship, enemy, axis, to_lead.length(),
			t.gun_axis_origin())


## The ship [param c] (at [param t]) should fire on: the nearest ship hostile
## to its faction in its fog-of-war picture, within RANGE of the turret (and
## its doctrine's intercept_range, if any) and inside the turret's reach.
static func pick_target(c: Character, t: Turret) -> Ship:
	var galaxy := Galaxy.find_for(t)
	var system := System.find_for(t)
	if galaxy == null or system == null or c.faction == null:
		return null
	var reach := RANGE
	var doctrine := c.faction.get_doctrine()
	if doctrine:
		reach = minf(reach, doctrine.intercept_range)
	var best: Ship = null
	var best_d := INF
	for s in Engagement.seen_by_side(c, galaxy):
		if not Hostility.hostile(c.faction, s.faction, system.arena) or System.find_for(s) != system:
			continue
		var d := t.global_position.distance_to(s.global_position)
		if d <= reach and d < best_d and t.can_reach(s.global_position):
			best = s
			best_d = d
	return best


## Points the sibling WeaponsCapability at the turret, so the trigger fires its guns.
func _bind_weapons() -> void:
	var console := get_parent() as Console
	var weapons := console.get_capability(WeaponsCapability) if console else null
	if weapons and system and weapons.system != system:
		weapons.system = system
