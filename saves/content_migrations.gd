class_name ContentMigrations
extends RefCounted
## Runs content migrations (ContentMigration) on a saved world as it is
## continued (saves slice 5, #40). Each is known by name: the world keeps the
## names it applied (WorldState.migrations, the `migrations` table) and runs
## every one it lacks, once, in order: mod load order, then manifest order. A
## new world marks every known one applied, since its scenario already has
## that content.
##
## Atomic without a transaction of its own: a migration only changes records
## in memory, and its objects and its name reach the save together, in the
## next save's one transaction, built or not (ObjectSave.note_built keeps one
## that can't be built). A crash before that save runs it again on the
## unchanged save.


## Every migration the loaded mods list, in the order they run.
static func known(registry: ContentRegistry) -> Array[ContentMigration]:
	var out: Array[ContentMigration] = []
	for id in registry.ids_in_order(&"migration"):
		var script := load(registry.path_of(id)) as GDScript
		var migration := script.new() as ContentMigration if script else null
		if migration == null:
			push_error("ContentMigrations: %s is not a ContentMigration script" % id)
			continue
		migration.id = id
		out.append(migration)
	return out


## The names of [param migrations], to mark a new world's (all applied).
static func names(migrations: Array[ContentMigration]) -> Array[StringName]:
	var out: Array[StringName] = []
	for m in migrations:
		out.append(m.id)
	return out


## Runs every one of [param migrations] that [param saved] hasn't applied,
## in order, and adds it to [code]saved.migrations[/code]. Returns the names
## of those that ran: one for another scenario, or on a save that kept no
## objects, is marked applied without running.
static func run(saved: WorldSave.Saved, migrations: Array) -> Array[StringName]:
	var ran: Array[StringName] = []
	for migration: ContentMigration in migrations:
		if migration.id in saved.migrations:
			continue
		saved.migrations.append(migration.id)
		if saved.objects == null:
			continue
		if not migration.scenarios.is_empty() and not saved.scenario_id in migration.scenarios:
			continue
		Log.log(["Content migration ", migration.id, " on ", saved.game_name], Log.MessageType.INFO)
		migration.migrate(saved)
		ran.append(migration.id)
	return ran
