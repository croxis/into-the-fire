extends GutTest
## Clients get their zones from Galaxy's MultiplayerSpawnerSystems, which only
## spawns scenes it lists. Every system in the content registry must be listed
## (b5:ran was not, so a client joining Ran had no zone to enter), in the same
## order on every machine: spawns name a scene by its place in the list.


func test_every_system_in_the_content_can_spawn_on_clients() -> void:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var spawner := galaxy.get_node("MultiplayerSpawnerSystems") as MultiplayerSpawner
	var listed := []
	for i in spawner.get_spawnable_scene_count():
		listed.append(ResourceUID.ensure_path(spawner.get_spawnable_scene(i)))
	for id in Content.registry.ids(&"system"):
		assert_has(listed, ResourceUID.ensure_path(Content.path_of(id)), id)
	assert_eq(listed.size(), Content.registry.ids(&"system").size(), "each once")
