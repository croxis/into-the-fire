extends ContentMigration
## The freighter's hull went from 100 to 500, the cargo shuttle's and the
## Starfury's to 200 (#62; owner, 2026-12-23). A saved ship keeps the share of
## its hull it had: a whole one would otherwise come back badly damaged, and
## start dumping cargo at the next hit. Its systems' points go with the hull
## (SystemHealth.DEFAULT_SHARE).

const TIMES := {&"b5:ea_freighter_medium": 5, &"b5:ea_shuttle_cargo": 2, &"b5:aurora_starfury": 2}


func migrate(world: WorldSave.Saved) -> void:
	for r: ObjectRecord in world.objects.records:
		if r.health == null or not TIMES.has(r.content_id):
			continue
		var times: int = TIMES[r.content_id]
		if r.health.hull > 0:  # -1: its scene's.
			r.health.hull *= times
		var points := r.health.system_points
		for i in points.size():
			points[i] *= times
		r.health.system_points = points  # A packed array is a copy: put it back.
