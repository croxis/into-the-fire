extends Node3D
class_name Bolt
## How a Shot looks: drawn each frame where the shot is at the moment this
## machine shows (Galaxy.shown_tick), growing as it weakens. Nothing else: the
## shot itself is data in its system's ShotField, and hits are the server's.

var shot: Shot
## The bolt mesh's own radius: scaled so the bolt is drawn its shot's size.
var _mesh_radius := 0.0
## Its gun's sound has played: once, the first frame the bolt is drawn at or
## after its fire tick. At once for this machine's own and the host's shots;
## for other ships' shots the fire event arrives before this machine draws the
## moment they fired, and the sound waits for the bolt.
var _sounded := false
## Which way it lies, worked out the first time it is drawn: a shot flies straight.
var _facing := Basis()
var _faced := false


func _ready() -> void:
	var mesh := get_node_or_null(^"MeshInstance3D") as MeshInstance3D
	if mesh and mesh.mesh is CapsuleMesh:
		_mesh_radius = (mesh.mesh as CapsuleMesh).radius


## The tick this machine draws the shot at: for a shot it predicted, and on the
## server, the tick its ships are drawn at (they move only when their zone is
## stepped, a tick at a time: drawn a fraction on, tick_factor, our own bolts
## jittered ahead of our ship by its speed times that fraction, and sat off the
## aim line while drifting; owner, 2026-12-14); on a client, other ships' shots
## at the moment it shows other ships (Galaxy.shown_tick).
func drawn_tick() -> float:
	return float(NetworkTime.tick) if _on_our_tick() else Galaxy.shown_tick(self)


func _on_our_tick() -> bool:
	return (shot and shot.predicted) or not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _process(_delta: float) -> void:
	if shot == null:
		return
	# A battle has hundreds of these to draw: each thing is worked out once.
	var ours := _on_our_tick()
	var at := float(NetworkTime.tick) if ours else Galaxy.shown_tick(self)
	if not _sounded and at >= shot.fire_tick:
		_sounded = true
		var gun := ShotField._gun_of(shot)
		if gun:
			gun.play_fire_sound()
	if not _faced:
		_faced = true
		var along := shot.velocity.normalized() if shot.velocity else Vector3.FORWARD
		var up := Vector3.UP if absf(along.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
		# The capsule lies along the root's z (its mesh is turned): point that along the flight.
		_facing = Basis.looking_at(along, up)
	var seconds := shot.seconds_at(at)
	var grow := shot.size_after(seconds)
	if shot.radius > 0.0 and _mesh_radius > 0.0:
		grow *= shot.radius / _mesh_radius  # Drawn the size it hits.
	global_transform = Transform3D(_facing.scaled(Vector3.ONE * grow),
			shot.position_after(seconds) if ours else _others_position(at))


## Where another ship's shot is drawn on a client at [param at]: relative to the body it
## moves with, as its shooter is drawn (Shot.drawn_position).
func _others_position(at: float) -> Vector3:
	var system := System.find_for(self)
	return shot.drawn_position(at, Galaxy.rails_tick(self), system.ephemeris if system else null)
