class_name FrameProbe
extends Node
## --frame-log: prints where other ships and their shots are relative to a
## station on rails (Babylon 5), on the server as it has them and on a client as
## it draws them, so tests/lag/frame_compare.py can line the two up by server
## tick. A debugging aid for star systems' frame-relative drawing (FrameShift,
## Shot.drawn_position); off unless the flag is given.
##
## Lines start with "FRAMELOG" and hold plain numbers, positions to the mm:
##   S <tick> B5 <x> <y> <z>                       server: the body, zone frame
##   S <tick> SHIP <id> <name> <dx> <dy> <dz>       server: a ship's offset from it
##   S <tick> SHOT <shooter> <fire_tick> <gun> <ox> <oy> <oz> <vx> <vy> <vz>
##                                                 server: a new shot, zone frame
##   C <at> <shown> SHIP <id> <name> <body> <dx> <dy> <dz>
##                                                 client: another ship as drawn
##   C <at> <shown> SHOT <shooter> <fire_tick> <gun> <body> <dx> <dy> <dz>
##                                                 client: another ship's shot as drawn
##   C <at> <shown> OWN <id> <name> <dx> <dy> <dz>
##                                                 client: the ship it flies itself, at <shown>
##   C <at> <shown> B5 <error>                      client: body node vs Ephemeris
## <at> is the server tick the client draws other ships at (Galaxy.shown_tick),
## <shown> the one it shows bodies at (Galaxy.rails_tick).

## The railed body the offsets are measured from.
const BODY := &"babylon_5"
## Client: log every this many frames (each drawn ship and shot).
const CLIENT_EVERY := 3

var galaxy: Galaxy
var _frames := 0
var _logged_shots := {}  # Server: shots already printed (by instance id).
var _last_tick := -1  # Server: the tick last printed (a frame may run no tick).


func _init(of: Galaxy) -> void:
	galaxy = of
	process_priority = 1000  # After ships are drawn (Ship._process).


func _process(_delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or galaxy == null:
		return
	for system in galaxy.zones.systems():
		var b5 := _body_node(system)
		if b5 == null:
			continue
		if multiplayer.is_server():
			_server(system, b5)
		else:
			_client(system, b5)
	_frames += 1


## The server, once per tick (after the frame's tick loop; a frame that runs two
## ticks prints the last only): the body, each free ship's offset from it, and
## each new shot.
func _server(system: System, b5: SpaceObject) -> void:
	var tick := NetworkTime.tick  # The tick rails and ships are at now (transform_after).
	if tick == _last_tick:
		return
	_last_tick = tick
	var at := b5.global_position
	print("FRAMELOG S %d B5 %s" % [tick, _v(at)])
	for o in system.get_objects():
		if o is Ship and not o.on_rails():
			print("FRAMELOG S %d SHIP %d %s %s" % [tick, o.ship_id, _n(o), _v(o.global_position - at)])
	for shot in system.shots.all():
		var key := shot.get_instance_id()
		if _logged_shots.has(key):
			continue
		_logged_shots[key] = tick
		print("FRAMELOG S %d SHOT %d %d %d %s %s" % [tick, _shooter(shot), shot.fire_tick, shot.gun_index,
				_v(shot.origin), _v(shot.velocity)])
	if _frames % 600 == 0:  # Forget shots long gone.
		for key in _logged_shots.keys():
			if tick - _logged_shots[key] > Shot.LIFETIME_TICKS * 2:
				_logged_shots.erase(key)


## A client, every few frames: each ship drawn from snapshots and each shot it
## didn't fire itself, offset from the body as drawn.
func _client(system: System, b5: SpaceObject) -> void:
	if _frames % CLIENT_EVERY != 0 or not galaxy.snapshot_clock.has_estimate():
		return
	var at := Galaxy.shown_tick(b5)
	var shown := Galaxy.rails_tick(b5)
	var body := b5.global_position
	var ephemeris := system.ephemeris
	if ephemeris and ephemeris.valid:
		var error := body.distance_to(ephemeris.position_of(BODY, System.seconds_at(shown)))
		print("FRAMELOG C %.3f %.3f B5 %.3f" % [at, shown, error])
	for o in system.get_objects():
		if o is Ship and o.is_predicted_here():
			print("FRAMELOG C %.3f %.3f OWN %d %s %s" % [at, shown, o.ship_id, _n(o),
					_v(o.global_position - body)])
		if o is Ship and not o.on_rails() and o.snapshots.is_drawn_here() and o.visible:  # Not hidden (ShipSnapshots.draw).
			print("FRAMELOG C %.3f %.3f SHIP %d %s %s %s" % [at, shown, o.ship_id, _n(o),
					_b(o.snapshots.frame.body), _v(o.global_position - body)])
	for shot in system.shots.all():
		if shot.predicted:
			continue
		var p := shot.drawn_position(at, shown, ephemeris)
		print("FRAMELOG C %.3f %.3f SHOT %d %d %d %s %s" % [at, shown, _shooter(shot), shot.fire_tick,
				shot.gun_index, _b(shot.frame_body), _v(p - body)])


static func _body_node(system: System) -> SpaceObject:
	for o in system.get_objects():
		var rails := o.get_component(OrbitRails) as OrbitRails
		if rails and rails.body_id == BODY:
			return o
	return null


static func _shooter(shot: Shot) -> int:
	return shot.shooter.ship_id if shot.shooter and is_instance_valid(shot.shooter) else 0


static func _v(v: Vector3) -> String:
	return "%.3f %.3f %.3f" % [v.x, v.y, v.z]


static func _n(o: Node) -> String:
	return String(o.name).replace(" ", "_")


static func _b(id: StringName) -> String:
	return String(id) if id != &"" else "-"
