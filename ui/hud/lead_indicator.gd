class_name LeadIndicator
extends Control
## Client: helps the pilot hit the selected ship (T) and the captain's priority
## target (P), and only those (owner, 2026-12-03). A ringed dot (the pip) marks
## where to aim for bolts to meet each, and an open cross where the guns point
## now: put the cross on the pip and fire. Shapes, not colours, tell them
## apart. Drawn for either ship, friend or foe (the colour says which), when the
## guns can reach it. With a subsystem selected (Y, TargetSelector) the
## selected ship's pip leads that subsystem rather than the ship's middle.
##
## Both are drawn at the pip's range, so they line up from any of the ship's
## cameras: the guns sit below the pilot's eye and well ahead of the chase
## camera. The target is led from where this client draws it, which is what the
## server checks the shot against (favour the shooter, ship_systems/weapons/).
## Part of a targeting HUD (HudLayer.targeting).

const PIP_RADIUS := 7.0
const PIP_DOT := 2.0
## The cross's arms, from and to this far from its middle, in pixels.
const CROSS_INNER := 5.0
const CROSS_OUTER := 13.0
const CROSS_COLOR := Color(0.55, 0.85, 1.0, 0.95)

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy


func _init() -> void:
	name = "LeadIndicator"


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _galaxy == null or not surface.begin(self, _galaxy):
		return
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var gun := armed_system(me)
	var own := me.current_ship if gun else null
	if own == null:
		return
	var system := System.find_for(own)
	if system == null:
		return
	var selected := _galaxy.hud.targets.target()
	var subsystem := _galaxy.hud.targets.subsystem()
	var cross_at := Vector3.INF
	for target in lead_targets(own, selected, PriorityIndicator.named_ship(own)):
		if system != System.find_for(target):
			continue
		var point := subsystem.aim_point() if target == selected and subsystem else Vector3.INF
		var aim := aim_at(own, target, gun, point)
		if aim.is_empty():
			continue
		if not cross_at.is_finite():
			cross_at = aim.cross  # The selected ship's range when it has a pip, else the priority's.
		var pip := surface.mark(aim.pip)
		if pip.on_screen:
			draw_set_transform_matrix(pip.frame)
			var color: Color = ContactBrackets.COLORS[ContactBrackets.side_of(target, me.faction, system.arena, me)]
			draw_arc(Vector2.ZERO, PIP_RADIUS, 0.0, TAU, 24, color, 2.0, true)
			draw_circle(Vector2.ZERO, PIP_DOT, color)
	if not cross_at.is_finite():
		return
	var cross := surface.mark(cross_at)
	if cross.on_screen:
		draw_set_transform_matrix(cross.frame)
		for arm: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(arm * CROSS_INNER, arm * CROSS_OUTER, CROSS_COLOR, 2.0)


## The ships [param own]'s guns are led to: the [param selected] one and the
## [param priority] target, once each, never [param own] itself.
static func lead_targets(own: Ship, selected: SpaceObject, priority: Ship) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	for s: SpaceObject in [selected, priority]:
		if s and s != own and s.takes_fire and not out.has(s):
			out.append(s)
	return out


## What [param me] fires from their console: the ship's Guns or a Turret (what
## the console's WeaponsCapability fires, found the same way a turret's gunner
## gets it: by its TurretCapability, so the turret's tick need not have run).
## Null: not at a console, or nothing there can fire.
static func armed_system(me: Character) -> Node:
	if me == null or me.current_console == null or me.current_ship == null:
		return null
	var console := me.current_console
	var weapons := console.get_capability(WeaponsCapability) as WeaponsCapability
	if weapons == null:
		return null
	var gunner := console.get_capability(TurretCapability) as TurretCapability
	var system: Node = gunner.turret() if gunner and gunner.turret() else weapons.system
	if system == null or not is_instance_valid(system):
		return null
	if system.has_method("is_operational") and not system.is_operational():
		return null
	return system


## Aiming [param own]'s guns at [param target] (world space) with [param system]
## (a ship's Guns node, or a Turret; null: own's Guns): {muzzle: where the bolts
## start, pip: where to point them, cross: where they point now, as far out as
## the pip}. Empty when there are no guns or no bolt would reach it before it is
## gone (Shot.LIFETIME_TICKS). [param point] (world space, finite) aims at that
## part of the target, a subsystem, instead of its middle; it moves with the
## target's velocity (its spin is left out: a small error at these ranges).
static func aim_at(own: Ship, target: SpaceObject, system: Node = null, point := Vector3.INF) -> Dictionary:
	var barrel := barrel_of(own, system)
	if barrel.is_empty():
		return {}
	var speed: float = barrel.speed
	var muzzle: Vector3 = barrel.origin
	var at := point if point.is_finite() else target.global_position
	# A ship as drawn from its snapshots; anything else doesn't move.
	var velocity := (target as Ship).snapshots.velocity() if target is Ship else target.linear_velocity
	var pip := AiPilot.lead_point(muzzle, own.linear_velocity, at, velocity, speed)
	var distance := pip.distance_to(muzzle)
	var seconds := distance / speed
	# lead_point gives the target's own position when no bolt can catch it: then
	# the target isn't at the pip when the bolt is.
	var met := at + (velocity - own.linear_velocity) * seconds
	if seconds > Shot.LIFETIME_TICKS * NetworkTime.ticktime or pip.distance_to(met) > 1.0:
		return {}
	var axis: Vector3 = barrel.axis
	return {"muzzle": muzzle, "pip": pip, "cross": muzzle + axis * distance}


## Where [param system]'s bolts start and point, and how fast they go: {origin,
## axis, speed}, or empty when it has no guns. A Turret is aimed by its gimbal;
## anything else (null: own's Guns) by its Gun nodes.
static func barrel_of(own: Ship, system: Node = null) -> Dictionary:
	if system is Turret:
		var turret := system as Turret
		var guns := turret.guns()
		if guns.is_empty():
			return {}
		var fast := 0.0
		for g in guns:
			fast += g.speed
		return {"origin": turret.gun_axis_origin(), "axis": turret.gun_axis(), "speed": fast / guns.size()}
	var guns_axis := AiPilot.gun_axis(own)
	if guns_axis.speed <= 0.0:
		return {}
	return {"origin": _muzzle(own), "axis": guns_axis.axis, "speed": guns_axis.speed}


## The middle of [param ship]'s guns. It has some (gun_axis gave a speed).
static func _muzzle(ship: Ship) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for g in ship.get_node("Guns").get_children():
		if g is Gun:
			sum += (g as Gun).global_position
			count += 1
	return sum / count
