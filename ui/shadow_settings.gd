class_name ShadowSettings
extends RefCounted
## The player's "Shadows" setting (owner, 2026-12-29). Per client, drawing only.
##
## - High: every light's shadows as its scene or script made them.
## - Low: the sun's shadows reach [constant LOW_DISTANCE] in 2 splits; other
##   lights (thrusters, cobra bays, bolts) cast none.
## - Off: no shadows.
##
## Put on every Light3D as it enters the tree, so new lights need nothing of
## their own. Set a light's shadow properties before it enters the tree:
## what it has then is what High gives back.

enum Quality { OFF, LOW, HIGH }

const SECTION := "graphics"
const KEY := "shadows"
const LOW_DISTANCE := 500.0
## Where a light keeps what it was made with.
const AUTHORED := &"authored_shadows"


static func quality() -> Quality:
	return clampi(int(PlayerConfig.get_config(SECTION, KEY, Quality.HIGH)),
			Quality.OFF, Quality.HIGH) as Quality


## Saves [param value] and puts it on every light.
static func set_quality(value: Quality) -> void:
	PlayerConfig.set_config(SECTION, KEY, value)
	apply()


## Puts the setting on the lights in [param tree], and on any added later.
static func start(tree: SceneTree) -> void:
	if not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)
	apply()


static func apply() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var value := quality()
	for light: Light3D in tree.root.find_children("*", "Light3D", true, false):
		apply_to(light, value)


static func apply_to(light: Light3D, value: Quality) -> void:
	var sun := light as DirectionalLight3D
	if not light.has_meta(AUTHORED):
		var made := {"enabled": light.shadow_enabled}
		if sun:
			made["distance"] = sun.directional_shadow_max_distance
			made["mode"] = sun.directional_shadow_mode
		light.set_meta(AUTHORED, made)
	var authored: Dictionary = light.get_meta(AUTHORED)
	var on: bool = authored["enabled"] and value != Quality.OFF
	if sun:
		var low := value == Quality.LOW
		sun.directional_shadow_max_distance = minf(authored["distance"], LOW_DISTANCE) \
				if low else float(authored["distance"])
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS \
				if low else authored["mode"]
	else:
		on = on and value == Quality.HIGH
	light.shadow_enabled = on


static func _on_node_added(node: Node) -> void:
	if node is Light3D:
		apply_to(node, quality())
