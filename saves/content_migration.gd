class_name ContentMigration
extends RefCounted
## One named change to the content of saved worlds (saves slice 5, #40),
## Factorio style: content a scenario gained after a world started reaches
## that world's save through a migration, which runs once per world.
##
## A mod lists its migrations in its manifest, in the order they run:
## [codeblock]
## [migration]
## add_europa_trade_station="uid://..."   ; a script extending ContentMigration
## [/codeblock]
## The key is its name (b5:add_europa_trade_station): never rename or reuse
## one, since saves remember it. See ContentMigrations for when they run.
##
## A migration edits the save's records (WorldSave.Saved) before any object
## is built: it sees the world as players left it, so it checks before it adds
## ("add the station unless that body has one"). It takes new IDs from
## [code]world.ids[/code]. It runs only on a save that kept its objects
## (format 2 and later): an older one takes its objects from the scenario as it
## is now, so its migrations are marked applied without running.

## This migration's content ID; set from the manifest.
var id: StringName
## The scenarios whose worlds it changes; empty: every one. A world of another
## scenario marks it applied without running it.
var scenarios: Array[StringName] = []


## Changes [param world]'s records. Runs at most once per world.
func migrate(_world: WorldSave.Saved) -> void:
	pass


## Adds [param record] to [param world]'s objects: built with the rest, and
## saved with the next save.
func add_object(world: WorldSave.Saved, record: ObjectRecord) -> void:
	world.objects.records.append(record)


## Whether [param world] has a station in [param system] within
## [param radius] metres of [param position]. Objects on rails are found by
## the position they were saved with, if any.
func has_station_near(world: WorldSave.Saved, system: StringName, position: Vector3, radius: float) -> bool:
	for r: ObjectRecord in world.objects.records:
		if r.is_station and r.system == system and r.motion != null \
				and r.motion.position.distance_to(position) <= radius:
			return true
	return false
