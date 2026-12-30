extends ContentMigration
## The Hyperion's post, 5 km from Io Trade Station (ShipPost, 2026-12-30): a world from
## before posts gets the one the Sandbox gives it now. It stays where it is until ordered back.


func _init() -> void:
	scenarios = [&"b5:sandbox"]


func migrate(world: WorldSave.Saved) -> void:
	for r: ObjectRecord in world.objects.records:
		if r.content_id == &"b5:hyperion" and r.name == "EASS Hyperion" and r.post == null:
			r.post = ShipPost.at(&"b5:sol_system", &"io_station", Vector3(5000, 0, 0))
