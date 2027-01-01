class_name Guns
extends Node3D
## A ship's guns (Ship.guns), fired together by a console's WeaponsCapability.
## Guns and turrets are numbered here, by their place in the scene, the same on
## every machine: fire events and snapshots name them so.
##
## Also how clients hear of shots (weapons netcode W3, W5): the server announces
## each shot and hit to the clients that know the ship, from here. A target tells
## of being hit from its own Guns, which every ship has, armed or not.

@export var damage := 0.0

var _list: Array[Gun] = []
var _turrets: Array[Turret] = []
var _turrets_found := false
var _ship: Ship
## Server: ship ID -> the tick the players aboard were last told it hit them (is_news).
var _told_of: Dictionary[int, int] = {}

## How often players are told of the same attacker again, at most (a second).
const TELL_TICKS := 60


func _enter_tree() -> void:
	_ship = get_parent() as Ship


## Whether any of its guns still works (ConsoleCapability.is_available).
func is_operational() -> bool:
	for gun in get_children():
		if gun is Gun and SystemHealth.efficiency_of(gun) > 0.0:
			return true
	return false


## Fires every gun ready at [param tick] (each has its own cooldown),
## for [param by] (Shot.sign).
func fire_at(tick: int, rewind := 0, client_tick := -1, by: Character = null) -> void:
	for gun in get_children():
		if gun is Gun:
			gun.fire_at(tick, rewind, client_tick, by)


## Every Gun under this node at any depth (a turret's too), in scene order
## (depth-first, so turret by turret): a fire event names its gun by its place
## here, the same on every machine with the same scene. A ship whose guns are
## all direct children (the Starfury) keeps the indices it had.
func list() -> Array[Gun]:
	if _list.is_empty():
		for g in find_children("*", "", true, false):
			if g is Gun:
				_list.append(g)
	return _list


## [param gun]'s place in list(), or -1.
func index_of(gun: Gun) -> int:
	return list().find(gun)


## The ship's turrets (Turret nodes under this one), in scene order: snapshots
## carry their angles in this order, the same on every machine.
func turrets() -> Array[Turret]:
	if not _turrets_found:
		_turrets_found = true
		for t in find_children("*", "", true, false):
			if t is Turret:
				_turrets.append(t)
	return _turrets


## Server: its turrets' angles for a snapshot, 2 bytes each (traverse then
## elevation per turret, about 0.0055 degrees a step); empty without turrets.
func encode_turret_angles() -> PackedByteArray:
	var out := PackedByteArray()
	var all := turrets()
	out.resize(all.size() * 4)
	for i in all.size():
		out.encode_u16(i * 4, _angle_to_u16(all[i].traverse))
		out.encode_u16(i * 4 + 2, _angle_to_u16(all[i].elevation))
	return out


## Turret angles from [param bytes] (encode_turret_angles), radians.
static func decode_turret_angles(bytes: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in range(0, bytes.size() - 1, 2):
		out.append(float(bytes.decode_u16(i)) / 65535.0 * TAU - PI)
	return out


static func _angle_to_u16(radians: float) -> int:
	return clampi(roundi((wrapf(radians, -PI, PI) + PI) / TAU * 65535.0), 0, 65535)


## Client: turns its turrets to [param angles] (a drawn snapshot), all but one a
## player on this machine is gunning (that one is predicted: TurretCapability).
func show_turret_angles(angles: PackedFloat32Array) -> void:
	var all := turrets()
	for i in mini(all.size(), angles.size() / 2):
		if all[i].gunned_here():
			continue
		all[i].traverse = angles[i * 2]
		all[i].elevation = angles[i * 2 + 1]
		all[i].show_angles()


## Server: tells the clients that know the ship that gun [param gun] (its
## place in list) fired [param shot] (a fire event, ShotField.encode_fire).
## Not its pilot's client: that one fired its own (prediction).
func announce_shot(gun: int, shot: Shot) -> void:
	var pilot := _ship.remote_pilot()
	var packet := ShotField.encode_fire(gun, shot)
	for peer in _knowing(pilot.multiplayer_id if pilot else 0):
		_shot_fired.rpc_id(peer, packet)


## Client: gun [param packet]'s gun fired (announce_shot on the server):
## fly that shot here, drawn with this ship.
@rpc("authority", "call_remote", "unreliable")
func _shot_fired(packet: PackedByteArray) -> void:
	if multiplayer.is_server():
		return
	var fire: Variant = ShotField.decode_fire(packet)
	var system := System.find_for(_ship)
	if fire == null or system == null or fire.gun < 0 or fire.gun >= list().size():
		return
	var gun := list()[fire.gun]
	var shot := gun.shot_from(fire.origin, fire.velocity, fire.tick)
	shot.gun_index = fire.gun
	system.shots.add(shot)


## Server: [param shot], fired by this ship, hit at [param at] (ShotField.hit).
## Told to the clients that know this ship, its pilot's too: each names the shot
## by the tick it knows it by (the pilot's client by its own input tick).
## Returns the peers told.
func announce_hit(shot: Shot, at: Vector3) -> Array[int]:
	var pilot := _ship.remote_pilot()
	var pilot_peer := pilot.multiplayer_id if pilot else 0
	var told := _knowing()
	for peer in told:
		var tick := shot.client_tick if peer == pilot_peer and shot.client_tick >= 0 else shot.fire_tick
		_shot_hit.rpc_id(peer, ShotField.encode_hit(shot.gun_index, tick, at))
	return told


## Server: this ship was hit at [param at]. The clients that know it but not
## the shooter (fog of war), so weren't told through it (announce_hit, the
## peers in [param told]), see the hit flash too (a struck event).
func announce_struck(at: Vector3, told: Array[int]) -> void:
	for peer in ShotField.struck_only(_knowing(), told):
		_struck.rpc_id(peer, ShotField.encode_struck(at))


## Server: [param shot], of another side, hit this ship: its players are told whose it was, as they may
## fight back (Hostility.hit_first) and their HUD and wing menu must show it.
func announce_attacker(shot: Shot) -> void:
	var shooter: Ship = shot.shooter if is_instance_valid(shot.shooter) else null
	var players := players_to_tell(shooter)
	if players and is_news(shot.shooter_id):
		for c in players:
			_ship.tell_player(c, _hit_by, shot.shooter_id)


## Server: the players aboard who may hear that [param shooter] hit them: those whose client has that
## ship. To the others it doesn't exist (fog of war).
func players_to_tell(shooter: Ship) -> Array[Character]:
	var out: Array[Character] = []
	if shooter:
		for c in _ship.get_crew():
			if c.is_player() and shooter.interest.is_held_by(c.multiplayer_id):
				out.append(c)
	return out


## Server: whether the players aboard weren't told of [param shooter_id] in the last TELL_TICKS. Notes that
## they are now.
func is_news(shooter_id: int) -> bool:
	for id: int in _told_of.keys():
		if NetworkTime.tick - _told_of[id] >= TELL_TICKS:
			_told_of.erase(id)
	if _told_of.has(shooter_id):
		return false
	_told_of[shooter_id] = NetworkTime.tick
	return true


## Client: the ship with [param shooter_id] hit this one, which a player here is aboard (announce_attacker).
@rpc("authority", "call_remote", "reliable")
func _hit_by(shooter_id: int) -> void:
	if not multiplayer.is_server():  # A host's has it already.
		_ship.damage_log.hit_by(shooter_id)


## Client: this ship was hit at the place [param packet] says, by a ship this
## client doesn't know (announce_struck): show the hit.
@rpc("authority", "call_remote", "unreliable")
func _struck(packet: PackedByteArray) -> void:
	if multiplayer.is_server():
		return
	var at: Variant = ShotField.decode_struck(packet)
	var system := System.find_for(_ship)
	if at != null and system:
		system.shots.show_hit(at)


## Client: one of this ship's shots hit (announce_hit on the server):
## drop it here and show the hit.
@rpc("authority", "call_remote", "unreliable")
func _shot_hit(packet: PackedByteArray) -> void:
	if multiplayer.is_server():
		return
	var hit: Variant = ShotField.decode_hit(packet)
	var system := System.find_for(_ship)
	if hit == null or system == null:
		return
	system.shots.remove_named(_ship, hit.gun, hit.tick)
	system.shots.show_hit(hit.position)


## Server: the peers that have the ship and know it (fog of war), but
## [param except].
func _knowing(except := 0) -> Array[int]:
	var knows := Callable()
	if _ship.galaxy:
		knows = func(peer: int) -> bool: return _ship.galaxy.interest.knows(peer, _ship)
	return _ship.snapshots.recipients(multiplayer.get_peers(), except, knows)
