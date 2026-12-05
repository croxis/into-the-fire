class_name VortexRing
extends Node3D
## A vortex forming at a gate's mouth before the vortex itself (owner,
## 2026-12-05: Crusade's crackling ring, during the gate's pylon flashes). A
## VortexStyle's optional [member VortexStyle.ring]; shown by the gate's
## VortexForming on drawing machines only. Cosmetic: the jump point still
## appears at the drive's vortex_delay.
##
## Its frame is the vortex's (mouth centre, the cone along -Z). Its "forming"
## animation is played stretched over the wait for the vortex, so key its
## pulses as fractions of that wait. It shows the direction by setting
## [member mesh]'s surface 0 to [member entry_material] or [member exit_material]
## (as VortexStyle does); a ring that does more overrides [method show_direction].

## Its AnimationPlayer with "forming".
@export var animation: NodePath = ^"Animation"
## The mesh whose surface 0 shows the direction (empty: none).
@export var mesh: NodePath
## Its look forming an entry (into hyperspace).
@export var entry_material: Material
## Its look forming an exit (out of hyperspace).
@export var exit_material: Material

## The direction it shows (a JumpVortex.Direction).
var shown_direction := JumpVortex.Direction.ENTRY


## Shows [param direction] (into or out of hyperspace).
func show_direction(direction: JumpVortex.Direction) -> void:
	shown_direction = direction
	var m := get_node_or_null(mesh) as MeshInstance3D if not mesh.is_empty() else null
	if m:
		m.set_surface_override_material(0,
				entry_material if direction == JumpVortex.Direction.ENTRY else exit_material)


## Its AnimationPlayer, or null.
func animation_player() -> AnimationPlayer:
	return get_node_or_null(animation) as AnimationPlayer


## Shows it [param seconds] into a wait of [param wait] seconds for the vortex:
## "forming" stretched over the wait, started once and left to play.
func show_at(seconds: float, wait: float) -> void:
	var player := animation_player()
	if player == null or not player.has_animation(&"forming"):
		return
	var length := player.get_animation(&"forming").length
	var speed := length / wait if wait > 0.0 else 1.0
	if player.current_animation != &"forming":
		player.play(&"forming", -1, speed)
		player.seek(clampf(seconds * speed, 0.0, length), true)
