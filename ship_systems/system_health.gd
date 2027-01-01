class_name SystemHealth
extends Node
## A ship system's own health (consoles slice 2, owner 2026-11-29): the system
## it sits under (its parent: a thruster, a gun, the launch bays) works at
## [method efficiency], its points over its maximum, linearly, and not at all
## once destroyed (0). A hit takes it down when it lands near the system
## (Ship.take_shot: the hull takes the damage too). No repair yet.
##
## Ships give their thrusters, guns and launch bays one when they enter the
## world (SystemHealth.equip); a scene may place its own to set other points.
## The server's points reach clients with the ship (Ship.system_points), so a
## damaged thruster pushes the same in the pilot's prediction as on the server.

## Emitted when its points change.
signal changed(health: SystemHealth)

## Its points when undamaged.
@export var max_points := 25.0
## A hit lands on it within this distance (metres) of the system, plus the
## system's own reach for big ones (a capital's engines).
@export var hit_radius := 6.0
## Its points now, 0 to max_points.
var points := -1.0:
	set(value):
		var clamped := clampf(value, 0.0, max_points)
		if is_equal_approx(clamped, points):
			return
		points = clamped
		_apply()
		changed.emit(self)


func _ready() -> void:
	if points < 0.0:
		points = max_points


## How well its system works: 1 undamaged, 0 destroyed, linear between.
func efficiency() -> float:
	return points / max_points if max_points > 0.0 else 0.0


func is_destroyed() -> bool:
	return points <= 0.0


## Takes [param amount] points of damage.
func damage(amount: float) -> void:
	points -= amount


## The system it belongs to.
func system() -> Node:
	return get_parent()


## Where to aim to hit it (world space): its system, or for launch bays (the
## Spawner, a container) its first bay.
func aim_point() -> Vector3:
	var s := get_parent()
	if s and s.has_method(&"find_free_spawner"):
		for bay in s.get_children():
			if bay is Node3D:
				return (bay as Node3D).global_position
	return (s as Node3D).global_position if s is Node3D else Vector3.INF


## Its name on the HUD: its system's path in the ship less the group it sits
## in (Engines/Thruster3: "Thruster3"; a turret's gun: "Hyperion Turret/Gun").
func label() -> String:
	var s := get_parent()
	if s and s.has_method(&"find_free_spawner"):
		return "Launch bays"
	if s is GravimetricDrive:
		return "Gravimetric drive"
	var ship := s.get_parent()
	while ship and not ship is Ship:
		ship = ship.get_parent()
	if ship == null:
		return String(s.name)
	var path := String(ship.get_path_to(s))
	var slash := path.find("/")
	return path.substr(slash + 1) if slash >= 0 else path


## Tells its system how well it works: a thruster's health scales its force.
func _apply() -> void:
	var s := get_parent()
	if s and &"health" in s and not s is Ship:
		s.health = efficiency()


## [param node]'s SystemHealth (a child), or null.
static func of(node: Node) -> SystemHealth:
	if node == null:
		return null
	for c in node.get_children():
		if c is SystemHealth:
			return c
	return null


## How well [param node] works: its SystemHealth's efficiency, 1 without one.
static func efficiency_of(node: Node) -> float:
	var h := of(node)
	return h.efficiency() if h else 1.0


## Gives [param ship]'s thrusters, guns and launch bays a SystemHealth each
## (those without one), worth [param share] of the hull's max_health. Run on
## server and clients alike, in scene order, so the list matches everywhere.
static func equip(ship: SpaceObject, share := DEFAULT_SHARE) -> void:
	for s in systems_to_equip(ship):
		if of(s) == null:
			var h := SystemHealth.new()
			h.name = "SystemHealth"
			h.max_points = maxf(1.0, ship.max_health * share)
			s.add_child(h)


## A system's default points as a share of its ship's hull.
const DEFAULT_SHARE := 0.25


## The nodes of [param ship] that are systems: its thrusters (under Engines),
## guns (Gun nodes under Guns, at any depth) and launch bays (its Spawner).
static func systems_to_equip(ship: SpaceObject) -> Array[Node]:
	var out: Array[Node] = []
	var engines := ship.get_node_or_null("Engines")
	if engines:
		for t in engines.get_children():
			if t is Node3D:
				out.append(t)
	var guns := ship.get_node_or_null("Guns")
	if guns:
		for g in guns.find_children("*", "", true, false):
			if g is Gun:
				out.append(g)
	var spawner := ship.get_node_or_null("Spawner")
	if spawner and spawner.has_method(&"find_free_spawner"):
		out.append(spawner)
	return out


## Every SystemHealth aboard [param ship], in scene order (the order its
## points are synced in).
static func all_of(ship: SpaceObject) -> Array[SystemHealth]:
	var out: Array[SystemHealth] = []
	# Filtered here: find_children's type matches engine classes, not class_names.
	for n in ship.find_children("*", "", true, false):
		if n is SystemHealth:
			out.append(n as SystemHealth)
	return out


## The SystemHealth of [param ship] a hit at [param at] (world space) lands
## on: the nearest whose system is within its hit_radius, or null.
static func hit_by(ship: SpaceObject, at: Vector3) -> SystemHealth:
	var best: SystemHealth = null
	var best_d := INF
	for h in (ship.system_healths if not ship.system_healths.is_empty() else all_of(ship)):
		var s := h.get_parent() as Node3D
		if s == null:
			continue
		var d := s.global_position.distance_to(at)
		# Launch bays: the Spawner is a container; its bays (children) are where.
		if s.has_method(&"find_free_spawner"):
			for bay in s.get_children():
				if bay is Node3D:
					d = minf(d, (bay as Node3D).global_position.distance_to(at))
		# A big system reaches further: the Hyperion's thrusters are drawn 20x.
		var reach := maxf(h.hit_radius, h.hit_radius * s.global_basis.get_scale().abs().x)
		if d <= reach and d < best_d:
			best = h
			best_d = d
	return best
