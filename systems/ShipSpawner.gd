extends MultiplayerSpawner
## A system's spawner of ships and other objects (System.add_ship,
## add_object). Godot only sends clients the scenes in its list, so besides the
## few its scene names it lists every scene of the content kinds in KINDS as it
## starts: a new hull or a mod's needs no edit here. Left out, a ship existed on
## the server alone while its crew still reached clients ("Node not found").
## Spawns name a scene by its place in the list: IDs are sorted and content must
## match at login, so the list is the same on every machine (as
## Galaxy._list_system_scenes).

const KINDS: Array[StringName] = [&"ship", &"object"]

## Where its scenes come from, instead of the Content autoload (tests). Set
## before it enters the tree.
var registry: ContentRegistry


func _ready() -> void:
	var content := registry if registry else Content.registry
	var listed := {}
	for i in get_spawnable_scene_count():
		listed[ResourceUID.ensure_path(get_spawnable_scene(i))] = true
	for kind in KINDS:
		for id in content.ids(kind):
			var path := ResourceUID.ensure_path(content.path_of(id))
			if not listed.has(path):
				add_spawnable_scene(path)
				listed[path] = true
