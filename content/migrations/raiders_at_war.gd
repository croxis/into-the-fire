extends ContentMigration
## The Raiders are at war with these everywhere (story events 2, #121; owner, 2026-12-30). Any
## score below 0 used to be war; now -10 only means attacks in a side's own systems, and the
## Raiders and the Earth Alliance of an older world would stop fighting in Ran and hyperspace.

const ENEMIES: Array[String] = ["Earth Alliance", "Centauri", "Narn", "Minbari"]


func _init() -> void:
	scenarios = [&"b5:sandbox", &"b5:testbox"]


func migrate(world: WorldSave.Saved) -> void:
	var raiders := world.factions.find_by_name("Raiders")
	for other in ENEMIES:
		var enemy := world.factions.find_by_name(other)
		if raiders and enemy:
			world.factions.set_score(raiders, enemy, mini(Hostility.score(raiders, enemy), Hostility.WAR))
