class_name WorldSpawner
extends RefCounted
## Server: builds world objects from their records (ObjectRecord) and writes
## their state back to records ([method record_of], before a save). The one
## path from records to nodes: a scenario's (ScenarioLoader.to_records) today,
## a save's later. The two directions sit together so they stay each other's
## inverse (test_world_records.gd).


## Builds every record in [param records] into its system in [param systems]
## (system content ID -> node; see [method spawn]), in order. One whose system
## isn't there (its scene failed to load, logged where it was loaded) is left
## out. So is one whose content no loaded mod has (a mod removed, saves #40):
## one warning per missing ID; a save keeps its rows (ObjectSave.note_built).
## Returns the objects built.
static func spawn_all(records: Array[ObjectRecord], systems: Dictionary, content: ContentRegistry,
		registry: FactionRegistry, peer_id: int, air_groups: AirGroups = null) -> Array[SpaceObject]:
	var built: Array[SpaceObject] = []
	var missing := {}  # content ID -> how many objects
	for record in records:
		var system: Node = systems.get(record.system)
		if system == null:
			continue
		if not content.has(record.content_id):
			missing[record.content_id] = missing.get(record.content_id, 0) + 1
			continue
		var object := spawn(record, system, content, registry, peer_id, air_groups)
		if object:
			built.append(object)
	for id: StringName in missing:
		Log.log(["Content ", id, " is missing (mod removed?): ", missing[id],
				" object(s) not built, kept in the save"], Log.MessageType.WARNING)
	return built


## Each System's Ephemeris in [param systems] (system content ID -> node), by
## the same ID: what ScenarioLoader.to_records places near-body starts by.
static func ephemerides_of(systems: Dictionary) -> Dictionary:
	var out := {}
	for id in systems:
		if systems[id] is System:
			out[id] = (systems[id] as System).ephemeris
	return out


## Builds [param record]'s object into [param system] (a System, or anything
## with add_ship, add_station and add_object), with its crew. Returns it, or
## null when its content can't be instanced. [param peer_id] is the server's
## peer, which owns NPCs' inputs. Crew in a wing go into [param air_groups]
## (the world's; none: not kept), as do the record's wings.
static func spawn(record: ObjectRecord, system: Node, content: ContentRegistry, registry: FactionRegistry,
		peer_id: int, air_groups: AirGroups = null) -> SpaceObject:
	var object := content.instantiate(record.content_id) as SpaceObject
	if object == null:
		push_error("Records: %s (%d) is not a SpaceObject scene" % [record.content_id, record.object_id])
		return null
	if record.name:
		object.name = record.name
	object.ship_id = record.object_id
	object.excluded_from_picture = record.excluded_from_picture
	object.invulnerable = record.invulnerable
	object.survives_zero_hull = record.survives_zero_hull  # Before its health: kept at 0.
	object.hull_was_lost = record.hull_lost  # Lost once: never again.
	if record.motion:
		object.position = record.motion.position
		object.quaternion = record.motion.basis.get_rotation_quaternion()  # Its scene's scale stays.
	if record.health:
		if record.health.hull >= 0:
			object.health = record.health.hull
		if not record.health.system_points.is_empty():
			object.system_points = record.health.system_points
	if record.rails:
		var rails := object.get_component(OrbitRails) as OrbitRails
		if rails:
			rails.body_id = record.rails.body_id  # Placed on its body as it enters the system.
			rails.offset = record.rails.offset
			if record.rails.turn != null:
				object.quaternion = record.rails.turn
		else:
			push_error("Records: %s has no OrbitRails to ride %s" % [record.content_id, record.rails.body_id])
	if record.jump_drive:
		var drive := object.get_component(JumpDrive) as JumpDrive
		if drive:
			drive.apply_state([record.jump_drive.target, record.jump_drive.since_tick,
					record.jump_drive.direction])
	if record.transponder:  # Before its crew, who get their cover from it.
		if object.transponder:
			object.transponder.cover_faction_id = record.transponder.faction_id
			object.transponder.blown = record.transponder.blown
		else:
			push_error("Records: %s has no Transponder to fit" % record.content_id)
	if record.adrift:
		var dumped := object.get_component(DumpedCargo) as DumpedCargo
		if dumped:
			dumped.expires_tick = record.adrift.expires_tick
	var ship := object as Ship
	if ship == null:  # An object that isn't a ship: a jump gate.
		system.add_object(object)
	elif ship.is_station:
		system.add_station(ship)
	else:
		system.add_ship(ship)
	if ship and record.ownership:
		ship.ownership = record.ownership.copy()
	if ship and record.post:
		ship.post = record.post.copy()
	if ship and record.motion:
		ship.linear_velocity = record.motion.linear_velocity
		ship.angular_velocity = record.motion.angular_velocity
	# Once in the world: its faction finds it through Galaxy and owns it.
	object.faction_id = record.faction_id
	if record.hangars:
		# A save knows its hangars: not stocked again. Their ships come back
		# as records of their own (ShipStorage.put_all, once all are built).
		for hangar in ShipStorage.all_of(object):
			if record.hangars.based_out.has(hangar.name):
				hangar.restore(record.hangars.based_out[hangar.name],
						record.hangars.replacing.get(hangar.name, []))
	if record.cargo:
		var hold := object.get_component(CargoHold) as CargoHold
		if hold:
			hold.restore(record.cargo.units, record.cargo.lots)
		else:
			Log.log(["Records: ", object.name, " has no hold for its saved cargo ", record.cargo.units],
					Log.MessageType.WARNING)
	var modules := object.get_components(Production)
	for cycle in record.production:
		if cycle.place < modules.size():
			(modules[cycle.place] as Production).restore(
					{"recipe": cycle.recipe, "running": cycle.running, "elapsed": cycle.elapsed})
	if ship == null:
		return object
	for wing in record.wings if air_groups else PackedStringArray():
		air_groups.add_wing(ship.ship_id, wing)
	for crew in record.crew:
		spawn_crew(ship, crew, registry, peer_id, air_groups)
	return object


## Spawns [param crew] aboard [param ship] (through its crew spawner, so
## clients get it): a member of its faction, in its wing of its carrier's air
## group in [param air_groups] (if given), seated at its console. Returns the
## character, or null if none could be spawned (the ship is full).
static func spawn_crew(ship: Ship, crew: ObjectRecord.Crew, registry: FactionRegistry, peer_id: int,
		air_groups: AirGroups = null) -> Character:
	var data := Character.pilot_data(crew.name, crew.faction_id, peer_id, crew.pilot_id, 0, crew.rank)
	data["on_duty"] = crew.on_duty
	data["wing_commander"] = crew.wing_commander
	var pilot := ship.spawn_crew(data)
	if pilot == null:
		return null
	var faction := registry.get_by_id(crew.faction_id) if registry else null
	if faction:
		faction.add_member(pilot)
	if crew.wing and air_groups:
		# A save's air groups have them already, in their place in the wing.
		if air_groups.carrier_of(pilot.pilot_id) != crew.wing_carrier_id \
				or air_groups.wing_of(pilot.pilot_id) != crew.wing:
			air_groups.add(crew.wing_carrier_id, crew.wing, pilot.pilot_id)
		air_groups.tag(pilot)
	if not crew.seat.is_empty():
		var console := ship.get_node_or_null(crew.seat) as Console
		if console == null:
			Log.log(["Records: no console ", crew.seat, " on ", ship.name], Log.MessageType.ERROR)
		else:
			console.occupy(pilot)
	return pilot


## Every object [param galaxy]'s systems hold that a save keeps
## (SpaceObject.kept_in_saves), as records, system by system, each followed by
## the ships kept in its hangars (stowed, hangars #45), numbered from the
## world's counters if they have no ID yet (ShipStorage.number_stored).
static func capture(galaxy: Galaxy, content: ContentRegistry = Content.registry) -> Array[ObjectRecord]:
	var records: Array[ObjectRecord] = []
	if galaxy.zones == null:
		return records  # Never in the tree: no world, no objects (records-only tests).
	for system in galaxy.zones.systems():
		# A save has numbered them already, before reading its counters (WorldSave).
		ShipStorage.number_stored(system.get_objects(), galaxy.state.ids)
		for object in system.get_objects():
			if not object.kept_in_saves or object.is_queued_for_deletion():
				continue
			var record := record_of(object, content)
			if record.content_id == &"":
				# No scene a content ID names: it could never be built again.
				Log.log(["Records: ", object.name, " (", object.ship_id, ") has no content ID; not kept"],
						Log.MessageType.WARNING)
				continue
			records.append(record)
			records.append_array(stored_of(object))
	return records


## The ships kept in [param object]'s hangars (ShipStorage), as they are kept,
## each marked with where (ObjectRecord.stowed): its carrier, hangar and place.
static func stored_of(object: SpaceObject) -> Array[ObjectRecord]:
	var out: Array[ObjectRecord] = []
	for hangar in ShipStorage.all_of(object):
		var place := 0
		for r in hangar.stored():
			if r.object_id == 0:
				push_error("Records: a ship in %s's %s has no ID; not kept" % [object.name, hangar.name])
				continue
			r.stowed = ObjectRecord.Stowed.new()
			r.stowed.carrier_id = object.ship_id
			r.stowed.hangar = hangar.name
			r.stowed.place = place
			place += 1
			out.append(r)
	return out


## [param object]'s state now, as a record: asked for before a save, never
## every tick. Content and its system are named by content ID from
## [param content]. Only NPC crew are kept: players come back through their
## logins. The record's wings stay empty: the world's AirGroups keeps them.
static func record_of(object: SpaceObject, content: ContentRegistry) -> ObjectRecord:
	var r := ObjectRecord.new()
	r.object_id = object.ship_id
	r.content_id = content.id_of(object.scene_file_path)
	r.kind = content.get_kind(r.content_id)
	r.name = String(object.name)
	var system := System.find_for(object)
	r.system = content.id_of(system.scene_file_path, &"system") if system else &""
	r.faction_id = object.faction_id
	r.invulnerable = object.invulnerable
	r.survives_zero_hull = object.survives_zero_hull
	r.hull_lost = object.hull_was_lost
	r.excluded_from_picture = object.excluded_from_picture
	r.motion = ObjectRecord.Motion.new()
	r.motion.position = system.place_by_clock(object.global_position) if system else object.global_position
	r.motion.basis = Basis(object.global_basis.get_rotation_quaternion())
	r.motion.linear_velocity = object.linear_velocity
	r.motion.angular_velocity = object.angular_velocity
	r.health = ObjectRecord.Hull.new()
	r.health.hull = object.health
	r.health.system_points = object.system_points
	var rails := object.get_component(OrbitRails) as OrbitRails
	if rails and rails.body_id != &"":
		r.rails = ObjectRecord.Rails.new()
		r.rails.body_id = rails.body_id
		r.rails.offset = rails.offset
		r.rails.turn = rails.turn()
	var drive := object.get_component(JumpDrive) as JumpDrive
	if drive:
		r.jump_drive = ObjectRecord.Drive.new()
		r.jump_drive.target = drive.target
		r.jump_drive.since_tick = drive.since_tick
		r.jump_drive.direction = drive.direction()
	if object.transponder and object.transponder.cover_faction_id != Transponder.NOBODY:
		r.transponder = ObjectRecord.Cover.new()
		r.transponder.faction_id = object.transponder.cover_faction_id
		r.transponder.blown = object.transponder.blown
	var dumped := object.get_component(DumpedCargo) as DumpedCargo
	if dumped:
		r.adrift = ObjectRecord.Adrift.new()
		r.adrift.expires_tick = dumped.expires_tick
	var hold := object.get_component(CargoHold) as CargoHold
	if hold and not hold.contents().is_empty():
		r.cargo = ObjectRecord.Cargo.new()
		r.cargo.units = hold.contents()
		r.cargo.lots = hold.lots()
	var modules := object.get_components(Production)
	for i in modules.size():
		var p := modules[i] as Production
		if p.recipe_id == &"":
			continue
		var cycle := ObjectRecord.Cycle.new()
		cycle.place = i
		cycle.recipe = p.recipe_id
		cycle.running = p.running
		cycle.elapsed = p.elapsed
		r.production.append(cycle)
	var hangars := ShipStorage.all_of(object)
	if not hangars.is_empty():
		r.hangars = ObjectRecord.Hangars.new()
		for hangar in hangars:
			var out := PackedInt64Array(hangar.based_out())
			out.sort()  # In one order, so unchanged spaces compare equal.
			r.hangars.based_out[hangar.name] = out
			var replacing := []
			for on_way in hangar.replacements():
				var copy := ObjectRecord.Replacement.new()  # Plain values for the writer thread.
				copy.content_id = on_way.content_id
				copy.faction_id = on_way.faction_id
				copy.paid = on_way.paid
				copy.elapsed = on_way.elapsed
				copy.cover_faction_id = on_way.cover_faction_id
				replacing.append(copy)
			if not replacing.is_empty():
				r.hangars.replacing[hangar.name] = replacing
	var ship := object as Ship
	r.is_station = ship != null and ship.is_station
	if ship and ship.ownership:
		r.ownership = ship.ownership.copy()
	if ship and ship.post:
		r.post = ship.post.copy()
	if ship:
		for c in ship.get_crew():
			if c.is_queued_for_deletion() or c.is_player():
				continue
			r.crew.append(_crew_record(ship, c))
	return r


static func _crew_record(ship: Ship, c: Character) -> ObjectRecord.Crew:
	var crew := ObjectRecord.Crew.new()
	crew.pilot_id = c.pilot_id
	crew.name = String(c.name)
	crew.faction_id = c.faction_id
	crew.rank = c.rank
	crew.on_duty = c.on_duty
	crew.wing = c.wing
	crew.wing_carrier_id = c.wing_carrier_id
	crew.wing_commander = c.wing_commander
	var console := c.current_console
	crew.seat = ship.get_path_to(console) if console and ship.is_ancestor_of(console) else NodePath()
	return crew
