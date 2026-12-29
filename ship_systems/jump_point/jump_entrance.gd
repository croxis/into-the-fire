class_name JumpEntrance
extends SpaceObjectComponent
## Where a ship passing a jump point's transition goes: hyperspace, the world's
## hyperspace zone (Zones.hyperspace), with its crew (ZoneTransfer). A gate's or
## jump drive's entry has a blue pair there (JumpDrive, owner 2026-12-05): the
## ship comes out of it, deep in and as far off its axis as it went in, and
## rides out of its mouth (VortexRide) at the speed it went in, or arriving_speed. Without a pair
## (a jump point made on its own) it arrives where it was, in hyperspace's
## coordinates. A world without hyperspace loses the ship, its crew handled as
## for any lost ship (owner, 2026-12-03).
##
## An entry in hyperspace (a gate opening for a ship there, JumpGateControl)
## leads out: its pair is the gate's blue exit in the gate's system, and the
## ship rides out of that the same way. With no pair, the ship is lost.
##
## A flash hides it leaving (owner, 2026-12-04, as in the show): shown by every
## machine that draws and knows the jump point. By then VortexLook has shrunk
## the ship to almost nothing.

## Server: [param ship] passed the transition.
signal entered(ship: Ship)

const FLASH_MATERIAL := preload("res://ships/jump_gates/four_pylon/jump_flash.tres")

## The flash's radius, metres (about the vortex's width at the transition).
@export var flash_radius := 400.0
## How long the flash lasts, seconds.
@export var flash_seconds := 0.8
## How long a ship takes to ride out of the blue pair, seconds (owner's
## reference clip: about 1.5 s in the tunnel after the flash).
@export var exit_seconds := 1.5
## How long a ship takes from crossing the yellow mouth to the transition,
## sucked in (EntryRide; owner, 2026-12-05).
@export var entry_seconds := 2.0
## How long an angled entry takes to ease onto its lane (EntryRide).
@export var smooth_seconds := 0.5
## The fastest a ship comes out of hyperspace, m/s from its exit; 0 for no cap
## (owner, 2026-12-13: Ran's gate points ships at Babylon 5, 50 km away, and a
## Starfury needs 30 km to stop from hyperspace's 1.5 km/s).
@export var leaving_speed := 1000.0
## The fastest a ship comes out into hyperspace, m/s from its exit; 0 for no cap but the
## zone's own (owner, 2026-12-28: it was the speed it went in, up to 1.5 km/s). What NPCs
## go in at (VortexEntry.ENTRY_SPEED), so all come out alike, well inside the beacon's halo.
@export var arriving_speed := 200.0

var _exit: WeakRef  # The blue pair in hyperspace, if any.


## Server: [param exit] (a blue exit in hyperspace) is where ships entering
## here come out.
func pair_with(exit: SpaceObject) -> void:
	_exit = weakref(exit)


## The blue exit ships entering here come out of, or null (none, or gone).
func exit_point() -> SpaceObject:
	var p: SpaceObject = _exit.get_ref() if _exit else null
	return p if p and not p.is_queued_for_deletion() else null


## Server: [param ship] passed the transition (VortexHazard) at [param tick].
func enter(ship: Ship, tick: int = NetworkTime.tick) -> void:
	Log.log(["Ship ", ship.name, " went through ", object.name if object else "?"], Log.MessageType.INFO)
	var at := ship.rides.position_at_tick_start(tick)
	for peer in watchers():
		_flash.rpc_id(peer, at)
	if DisplayServer.get_name() != "headless":
		show_flash(at)  # The host's own screen.
	entered.emit(ship)
	var galaxy := Galaxy.find_for(self)
	var hyperspace := galaxy.zones.hyperspace() if galaxy else null
	var exit := exit_point()
	# Into hyperspace, or out of it through a gate's opening for a ship there
	# (JumpGateControl): to the system of its blue pair.
	var to := hyperspace
	if hyperspace != null and hyperspace == System.find_for(self):
		to = System.find_for(exit) if exit else null
	if to == null or to == System.find_for(self):
		ship.destroy("the way it went leads nowhere")
		return
	if exit == null or System.find_for(exit) != to:
		# Riding in, its nose is along the axis: on that way at its mouth speed.
		var velocity := -ship.global_basis.z * exit_speed(ship) if ship.rides.entry \
				else ship.linear_velocity - ship.reference_velocity()
		if to.speed_limit > 0.0:
			velocity = velocity.limit_length(to.speed_limit)
		if arriving_speed > 0.0 and to == hyperspace:
			velocity = velocity.limit_length(arriving_speed)
		ZoneTransfer.move(ship, to, ship.global_transform, velocity, ship.angular_velocity)
		return
	var hazard: VortexHazard = object.get_component(VortexHazard)
	# Where it crossed in the vortex's frame then (it moves on a gate's rails).
	var frame := hazard.frame_at(tick) if hazard else object.global_transform
	var local := frame.affine_inverse() * at
	var exit_hazard: VortexHazard = exit.get_component(VortexHazard)
	var depth := exit_hazard.transition_depth if exit_hazard else -local.z
	# From the next tick: the new ship first ticks then (it joins this one's
	# tick signal while it is being emitted).
	# Where the exit is when the ride starts: on a gate's rails, one tick on.
	var exit_frame := exit_hazard.frame_at(tick + 1) if exit_hazard else exit.global_transform
	var speed := exit_speed(ship)
	if to.speed_limit > 0.0:
		speed = minf(speed, to.speed_limit)  # Hyperspace's: it slows to it on the ride.
	if leaving_speed > 0.0 and to != hyperspace:
		speed = minf(speed, leaving_speed)
	elif arriving_speed > 0.0 and to == hyperspace:
		speed = minf(speed, arriving_speed)
	var ride := VortexRide.out_of(exit_frame, Vector2(local.x, local.y), depth,
			speed, tick + 1, roundi(exit_seconds / NetworkTime.ticktime),
			exit_hazard.length if exit_hazard else 0.0, OrbitRails.velocity_of(exit, tick + 1),
			VortexRide.roll_in(frame, ship.global_basis))
	var moved := ZoneTransfer.move(ship, to, ride.start, Vector3.ZERO, Vector3.ZERO, ride.to_data())
	if moved and moved.galaxy:
		# Its own sensors see the vortex around it now, not at the next scan:
		# the pilot is shown the tunnel they are in.
		moved.sensor_check(exit)
		moved.galaxy.fog.refresh()


## How fast [param ship] leaves the blue exit: the speed it crossed the yellow
## mouth at (owner, 2026-12-05), or, not riding in, its speed now; at most
## Jolt's speed limit. Relative to what "stopped" meant where it entered
## (Ship.reference_velocity: beside Babylon 5, B5's 2.26 km/s orbit isn't
## carried into hyperspace; owner, 2026-12-06).
static func exit_speed(ship: Ship) -> float:
	# Riding into a vortex that moves (a gate's on rails, owner 2026-12-07):
	# its speed relative to the vortex as it crossed the mouth.
	if ship.rides.entry and ship.rides.entry.drift != Vector3.ZERO:
		return minf(ship.rides.entry.entry_speed(),
				ProjectSettings.get_setting("physics/jolt_physics_3d/limits/max_linear_velocity", 20000.0))
	var velocity := ship.rides.entry.start_velocity if ship.rides.entry else ship.motion_velocity()
	var speed := (velocity - ship.reference_velocity()).length()
	return minf(speed, ProjectSettings.get_setting("physics/jolt_physics_3d/limits/max_linear_velocity", 20000.0))


## Clients: a ship left for hyperspace at [param at].
@rpc("authority", "call_remote", "reliable")
func _flash(at: Vector3) -> void:
	show_flash(at)


## A blue-white flash at world [param at] in this jump point's system, which
## frees itself when done. Returns it.
func show_flash(at: Vector3) -> Node3D:
	var system := System.find_for(self)
	if system == null:
		return null
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var flash := MeshInstance3D.new()
	flash.name = "JumpFlash"
	flash.mesh = quad
	flash.material_override = FLASH_MATERIAL
	flash.extra_cull_margin = flash_radius
	system.add_child(flash)
	flash.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * flash_radius), at)  # Scale = radius.
	flash.set_instance_shader_parameter(&"redness", 0.0)  # White, not the pylons' red.
	flash.set_instance_shader_parameter(&"intensity", 0.0)
	var tween := flash.create_tween()
	tween.tween_method(func(v: float) -> void: flash.set_instance_shader_parameter(&"intensity", v),
			0.0, 2.0, flash_seconds * 0.25)
	tween.tween_method(func(v: float) -> void: flash.set_instance_shader_parameter(&"intensity", v),
			2.0, 0.0, flash_seconds * 0.75)
	tween.tween_callback(flash.queue_free)
	return flash
