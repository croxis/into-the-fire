class_name VortexStyle
extends Node3D
## How a jump point's vortex looks: one style scene per look (Babylon 5, Crusade,
## a mod's), chosen by each client (owner, 2026-12-05). Purely cosmetic: it is
## made only on machines that draw (VortexVisual), never on a dedicated server,
## and nothing that decides play reads it. Its frame is the jump point's: origin
## at the mouth centre, the cone along -Z; draw it over the hazard's cone
## (VortexHazard: mouth 1325 x 1780 m, 13.3 km long) so pilots see the walls
## that kill.
##
## A style scene has an AnimationPlayer with "open" and "close". The jump point's
## VortexTimeline plays them stretched to its own times (TimedEffect), so a style
## never changes when ships may jump. The shrink and the leaving flash are
## shared by every style (VortexLook, JumpEntrance), not part of one.
##
## This base shows the direction by setting [member mesh]'s surface 0 to
## [member entry_material] or [member exit_material]; a style that does more
## overrides [method show_direction].

## Its name in the options menu ("Babylon 5").
@export var title := ""
## Optional: a VortexRing scene shown at a gate's mouth while it opens, before
## the vortex appears (VortexForming). Null: nothing until the vortex.
@export var ring: PackedScene
## Its AnimationPlayer with "open" and "close".
@export var animation: NodePath = ^"Animation"
## The mesh whose surface 0 shows the direction (empty: none).
@export var mesh: NodePath
## An entry's look: into hyperspace (B5: yellow, swirling inward).
@export var entry_material: Material
## An exit's look: out of hyperspace (B5: blue, swirling outward).
@export var exit_material: Material


## Shows [param direction] (a JumpVortex.Direction).
func show_direction(direction: JumpVortex.Direction) -> void:
	var m := get_node_or_null(mesh) as MeshInstance3D if not mesh.is_empty() else null
	if m:
		m.set_surface_override_material(0,
				entry_material if direction == JumpVortex.Direction.ENTRY else exit_material)


## Its AnimationPlayer, or null.
func animation_player() -> AnimationPlayer:
	return get_node_or_null(animation) as AnimationPlayer
