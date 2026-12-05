class_name VortexLook
extends SpaceObjectComponent
## How ships look going into a yellow entry vortex (owner, 2026-12-04): they
## shrink with depth, as if the tunnel were much longer than it is (the show
## scaled the model down), down to almost nothing at the transition, where
## JumpEntrance's flash hides them leaving. Coming out of a blue exit (riding
## out from the transition, VortexRide) they grow back the same way.
##
## Only the look, on machines that draw (not a headless server): the ship's
## visible parts (GeometryInstance3D: meshes, thruster sprites) are scaled
## about its origin. Its body, thrusters and collision shapes keep their size,
## so flight and prediction don't change. The ship the local player is aboard
## is the exception: from inside, the vortex is a tunnel (owner, 2026-12-05),
## so it shrinks just as the cone narrows (tunnel_scale_at) and the view with
## it (Ship.view_scale, ZoneView.tunnel_view): the walls stay as far away.

## How fast ships shrink: scale = (1 - depth / transition depth) ^ this.
@export var shrink_power := 2.0
## The smallest a ship is drawn, times its size.
@export var smallest := 0.001

var _galaxy: Galaxy
## Ship instance ID -> {"ship": WeakRef, "parts": {part: its own transform}}.
var _shrunk := {}


func _ready() -> void:
	_galaxy = Galaxy.find_for(self)
	set_process(DisplayServer.get_name() != "headless")


func _exit_tree() -> void:
	_restore_all()


func _process(_delta: float) -> void:
	var me := _galaxy.zones.player_character(LocalGameManager.player_id) if _galaxy else null
	update_looks(Galaxy.shown_tick(self), me.current_ship if me else null)


## How big a ship is drawn [param depth] metres in from the mouth, times its size.
func scale_at(depth: float) -> float:
	var hazard: VortexHazard = object.get_component(VortexHazard) if object else null
	if hazard == null or depth <= 0.0:
		return 1.0
	var f := clampf(depth / hazard.transition_depth, 0.0, 1.0)
	return maxf(smallest, pow(1.0 - f, shrink_power))


## How big the ship the local player is aboard is drawn [param depth] metres
## in, and their view with it: as much as the cone has narrowed there.
func tunnel_scale_at(depth: float) -> float:
	var hazard: VortexHazard = object.get_component(VortexHazard) if object else null
	if hazard == null or depth <= 0.0:
		return 1.0
	return maxf(smallest, 1.0 - depth / hazard.length)


## Shrinks the ships in this vortex at [param tick] and gives the others back
## their size. [param own] (the ship the local player is aboard) shrinks with
## the tunnel.
func update_looks(tick: int, own: Ship) -> void:
	var timeline: VortexTimeline = object.get_component(VortexTimeline) if object else null
	var hazard: VortexHazard = object.get_component(VortexHazard) if object else null
	var system := System.find_for(self)
	if timeline == null or hazard == null or system == null or not timeline.is_open(tick):
		_restore_all()
		return
	var to_point := object.global_transform.affine_inverse()
	var inside := {}
	for ship in system.get_ships():
		if ship.is_queued_for_deletion():
			continue
		var local := to_point * ship.global_position
		if -local.z > 0.0 and hazard.in_reach(local, ship.visual_radius()):
			inside[ship.get_instance_id()] = true
			var s := tunnel_scale_at(-local.z) if ship == own else scale_at(-local.z)
			_shrink(ship, s)
			ship.view_scale = s if ship == own else 1.0
	for id in _shrunk.keys():
		if not inside.has(id):
			_restore(id)


func _shrink(ship: Ship, s: float) -> void:
	var id := ship.get_instance_id()
	if not _shrunk.has(id):
		_shrunk[id] = {"ship": weakref(ship), "parts": _parts_of(ship)}
	var to_ship := ship.global_transform.affine_inverse()
	var scale := Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3.ZERO)
	var parts: Dictionary = _shrunk[id].parts
	for part: Node3D in parts:
		if not is_instance_valid(part):
			continue
		# The part's parent in the ship's frame; the part is scaled about the ship's origin.
		var parent := to_ship * (part.get_parent() as Node3D).global_transform
		part.transform = parent.affine_inverse() * scale * parent * (parts[part] as Transform3D)


## The ship's outermost visible parts, with their own transforms: a part under
## another visible part moves with it.
func _parts_of(ship: Ship) -> Dictionary:
	var parts := {}
	for n in ship.find_children("*", "GeometryInstance3D", true, false):
		var part := n as GeometryInstance3D
		if SpaceObject.owning(part) != ship or part.get_viewport() != ship.get_viewport() \
				or not part.get_parent() is Node3D:
			continue  # Another object's, or drawn in a SubViewport (a screen).
		var above := part.get_parent()
		var nested := false
		while above != ship:
			if above is GeometryInstance3D:
				nested = true
				break
			above = above.get_parent()
		if not nested:
			parts[part] = part.transform
	return parts


func _restore(id: int) -> void:
	var entry: Dictionary = _shrunk.get(id, {})
	_shrunk.erase(id)
	if entry.is_empty() or entry.ship.get_ref() == null:
		return
	(entry.ship.get_ref() as Ship).view_scale = 1.0
	for part: Node3D in entry.parts:
		if is_instance_valid(part):
			part.transform = entry.parts[part]


func _restore_all() -> void:
	for id in _shrunk.keys():
		_restore(id)
