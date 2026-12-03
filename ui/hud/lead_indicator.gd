class_name LeadIndicator
extends Control
## Client: helps the pilot hit the selected ship (T). A ringed dot (the pip)
## marks where to aim for bolts to meet it, and an open cross where the guns
## point now: put the cross on the pip and fire. Shapes, not colours, tell them
## apart. Not drawn for the player's own side, nor for a ship out of reach.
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
	var target := _galaxy.hud.targets.target()
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := armed_ship(me)
	if target == null or own == null or target == own:
		return
	var system := System.find_for(own)
	if system == null or system != System.find_for(target):
		return
	var side := ContactBrackets.side_of(target, me.faction, system.arena)
	if side == ContactBrackets.Side.OWN:
		return
	var aim := aim_at(own, target)
	if aim.is_empty():
		return
	var pip := surface.mark(aim.pip)
	if pip.on_screen:
		draw_set_transform_matrix(pip.frame)
		var color: Color = ContactBrackets.COLORS[side]
		draw_arc(Vector2.ZERO, PIP_RADIUS, 0.0, TAU, 24, color, 2.0, true)
		draw_circle(Vector2.ZERO, PIP_DOT, color)
	var cross := surface.mark(aim.cross)
	if cross.on_screen:
		draw_set_transform_matrix(cross.frame)
		for arm: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(arm * CROSS_INNER, arm * CROSS_OUTER, CROSS_COLOR, 2.0)


## The ship whose own guns (its Guns node) [param me] fires from their console,
## or null. A turret's gunner aims the turret, not the ship: none yet.
static func armed_ship(me: Character) -> Ship:
	if me == null or me.current_console == null or me.current_ship == null:
		return null
	var weapons := me.current_console.get_capability(WeaponsCapability) as WeaponsCapability
	if weapons == null or not weapons.is_available():
		return null
	return me.current_ship if weapons.system == me.current_ship.get_node_or_null("Guns") else null


## Aiming [param own]'s guns at [param target] (world space): {muzzle: the
## middle of the guns, pip: where to point them, cross: where they point now, as
## far out as the pip}. Empty when there are no guns or no bolt would reach it
## before it is gone (Shot.LIFETIME_TICKS).
static func aim_at(own: Ship, target: Ship) -> Dictionary:
	var guns := AiPilot.gun_axis(own)
	var speed: float = guns.speed
	if speed <= 0.0:
		return {}
	var muzzle := _muzzle(own)
	var at := target.global_position
	var velocity := target.snapshots.velocity()
	var pip := AiPilot.lead_point(muzzle, own.linear_velocity, at, velocity, speed)
	var distance := pip.distance_to(muzzle)
	var seconds := distance / speed
	# lead_point gives the target's own position when no bolt can catch it: then
	# the target isn't at the pip when the bolt is.
	var met := at + (velocity - own.linear_velocity) * seconds
	if seconds > Shot.LIFETIME_TICKS * NetworkTime.ticktime or pip.distance_to(met) > 1.0:
		return {}
	var axis: Vector3 = guns.axis
	return {"muzzle": muzzle, "pip": pip, "cross": muzzle + axis * distance}


## The middle of [param ship]'s guns. It has some (gun_axis gave a speed).
static func _muzzle(ship: Ship) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for g in ship.get_node("Guns").get_children():
		if g is Gun:
			sum += (g as Gun).global_position
			count += 1
	return sum / count
