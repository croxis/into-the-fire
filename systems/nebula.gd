@tool
class_name Nebula
extends Resource
## A background nebula: a picture on the sky, at infinity (owner 2026-12-06).
## List it on a SpaceBackdrop (SystemSky, the title screen); one resource can
## serve many systems. The sky shader (systems/space_sky.gdshader) draws it
## before anything else, the star field adds its stars over it, and metal
## reflects it.
##
## The picture is laid on the sky by angle: across, width_deg of azimuth round
## its centre; up, height_deg of elevation. So a 360-degree nebula is a band
## all the way round (as a cylinder would be), and a small one a patch. Its
## edges fade out (edge_fade), so a picture needs no transparent border.

## The picture. Its alpha, if any, is how much of it shows.
@export var texture: Texture2D:
	set(value):
		texture = value
		emit_changed()
## Where its centre is, seen from the system (any length).
@export var direction := Vector3(0, 0, -1):
	set(value):
		direction = value
		emit_changed()
## Turns it about its centre (degrees).
@export_range(-180.0, 180.0, 0.1, "degrees") var roll_deg := 0.0:
	set(value):
		roll_deg = value
		emit_changed()
## How wide it is on the sky (degrees; 360: all the way round).
@export_range(1.0, 360.0, 0.1, "degrees") var width_deg := 90.0:
	set(value):
		width_deg = value
		emit_changed()
## How tall (degrees); 0: as the picture's shape says.
@export_range(0.0, 180.0, 0.1, "degrees") var height_deg := 0.0:
	set(value):
		height_deg = value
		emit_changed()
## How bright it is drawn.
@export_range(0.0, 8.0, 0.01) var energy := 1.0:
	set(value):
		energy = value
		emit_changed()
@export var tint := Color.WHITE:
	set(value):
		tint = value
		emit_changed()
## How much of each edge fades out (a fraction of its width and height).
@export_range(0.0, 0.5, 0.01) var edge_fade := 0.1:
	set(value):
		edge_fade = value
		emit_changed()

@export_group("Fill light")
## Its glow on ships: a directional light from it (pick its main colour). The
## brightest nebula of a system gives the light; 0: none.
@export var light_color := Color(0.36, 0.22, 1.0):
	set(value):
		light_color = value
		emit_changed()
@export_range(0.0, 2.0, 0.01) var light_energy := 0.1:
	set(value):
		light_energy = value
		emit_changed()


## Its height on the sky (degrees).
func height() -> float:
	if height_deg > 0.0 or texture == null:
		return height_deg if height_deg > 0.0 else width_deg
	return width_deg * texture.get_height() / float(texture.get_width())


## Its frame on the sky: -Z at its centre, +Y its up, +X its right.
func frame() -> Basis:
	var forward := direction.normalized()
	var up := Vector3.UP if absf(forward.dot(Vector3.UP)) < 0.99 else Vector3.BACK
	return Basis.looking_at(forward, up).rotated(forward, deg_to_rad(roll_deg))


## Where [param look] (a direction) falls on the picture (0 to 1 each way,
## v down): what the sky shader works out for each pixel.
func uv_at(look: Vector3) -> Vector2:
	var f := frame()
	var d := look.normalized()
	var across := atan2(d.dot(f.x), d.dot(-f.z))
	var up := asin(clampf(d.dot(f.y), -1.0, 1.0))
	return Vector2(0.5 + across / deg_to_rad(width_deg), 0.5 - up / deg_to_rad(height()))


## True when [param look] falls on it.
func covers(look: Vector3) -> bool:
	var uv := uv_at(look)
	return uv.x >= 0.0 and uv.x <= 1.0 and uv.y >= 0.0 and uv.y <= 1.0
