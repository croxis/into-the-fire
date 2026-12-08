class_name HullTint
extends Node
## A stand-in hull's colour (owner, 2026-12-06: Raiders fly recoloured
## Starfuries and Hyperions until their own models exist). Lays one unshaded
## multiply overlay over every mesh (not particles or sprites) at or under
## [member targets], relative to its parent, so the texture's detail still
## shows through the colour.
## Looks only: nothing on the server reads it.

@export var color := Color(0.85, 0.35, 0.25)
## Nodes whose meshes are tinted, with everything under them. Leave out
## cockpit glass and other parts that should keep their own look.
@export var targets: Array[NodePath] = []


func _ready() -> void:
	var overlay := StandardMaterial3D.new()
	overlay.albedo_color = color
	overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	var root := get_parent()
	for path in targets:
		var node := root.get_node_or_null(path)
		if node == null:
			push_warning("HullTint: no node at %s under %s" % [path, root.name])
			continue
		_tint(node, overlay)


func _tint(node: Node, overlay: Material) -> void:
	# Meshes only: a turret's muzzle flash or particles keep their own colour.
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_overlay = overlay
	for child in node.get_children():
		_tint(child, overlay)
