class_name ScenarioLoader
extends RefCounted
## Checks a Scenario and turns it into a world. Server only.
##
## Three steps, so each can be tested on its own:
## 1. [method validate]: every reference resolves. Nothing is built from a
##    scenario that fails, so a typo gives a list of errors, not half a world.
## 2. [method build_factions]: the faction registry. Galaxy does this before
##    loading systems, so factions exist before anything joins them.
## 3. [method populate]: ships and crew, once the systems are in the tree.

## Content kinds a scenario entry (ScenarioShip) may place: ships and stations,
## and other objects (a jump gate, a jump point). Only ships take crew.
const PLACEABLE_KINDS: Array[StringName] = [&"ship", &"object"]


## Everything wrong with [param scenario], or an empty array.
static func validate(scenario: Scenario, content: ContentRegistry) -> PackedStringArray:
	var errors := PackedStringArray()
	var names := {}
	for f in scenario.factions:
		if f.name.is_empty():
			errors.append("a faction has no name")
		elif names.has(f.name):
			errors.append("faction '%s' is listed twice" % f.name)
		names[f.name] = true
	var parents := {}
	for f in scenario.factions:
		parents[f.name] = f.parent
	# Whether faction [param above] is [param below] or an ancestor of it (loops stop).
	var in_line := func(above: String, below: String) -> bool:
		var seen := {}
		var n := below
		while n != "" and not seen.has(n):
			if n == above:
				return true
			seen[n] = true
			n = parents.get(n, "")
		return false
	for f in scenario.factions:
		if f.parent and not names.has(f.parent):
			errors.append("faction '%s' has unknown parent '%s'" % [f.name, f.parent])
		for other: String in f.relations:
			if not names.has(other):
				errors.append("faction '%s' has a relation with unknown faction '%s'" % [f.name, other])
			elif other == f.name:
				errors.append("faction '%s' has a relation with itself" % f.name)
			elif in_line.call(other, f.name) or in_line.call(f.name, other):
				# A parent and its children are one chain of command: a child
				# inherits its parent's standings (Hostility).
				errors.append("faction '%s' has a relation with '%s', above or below it" % [f.name, other])
			elif absi(f.relations[other]) > 10:
				errors.append("faction '%s': relation with '%s' is %d, outside -10..10" % [
						f.name, other, f.relations[other]])

	for id in scenario.systems:
		if not content.has(id):
			errors.append("unknown system '%s'" % id)
		elif content.get_kind(id) != &"system":
			errors.append("system '%s' is of kind '%s', not 'system'" % [id, content.get_kind(id)])
	for id in scenario.arena_systems + scenario.any_console_systems:
		if id not in scenario.systems:
			errors.append("rules for system '%s', which is not in the scenario's systems" % id)
	for id in scenario.hyperspace_points:
		if id not in scenario.systems:
			errors.append("hyperspace point for system '%s', which is not in the scenario's systems" % id)

	for ship in scenario.ships:
		var label := ship.ship_name if ship.ship_name else String(ship.content_id)
		var kind := content.get_kind(ship.content_id)
		if not content.has(ship.content_id):
			errors.append("ship '%s': unknown content '%s'" % [label, ship.content_id])
		elif kind not in PLACEABLE_KINDS:
			errors.append("ship '%s': '%s' is of kind '%s', not 'ship' or 'object'" % [
					label, ship.content_id, kind])
		elif kind != &"ship" and not ship.crew.is_empty():
			# Only ships have consoles; a gate is never crewed (owner, 2026-12-04).
			errors.append("ship '%s': '%s' is of kind '%s' and takes no crew (only ships do)" % [
					label, ship.content_id, kind])
		elif kind != &"ship" and not ship.wings.is_empty():
			errors.append("ship '%s': '%s' is of kind '%s' and has no air group (only ships do)" % [
					label, ship.content_id, kind])
		if ship.system not in scenario.systems:
			errors.append("ship '%s': system '%s' is not in the scenario's systems" % [label, ship.system])
		if ship.near_body != &"" and ship.rails_body != &"":
			errors.append("ship '%s': on rails and near a body at once" % label)
		if ship.faction and not names.has(ship.faction):
			errors.append("ship '%s': unknown faction '%s'" % [label, ship.faction])
		for crew in ship.crew:
			if crew.faction and not names.has(crew.faction):
				errors.append("crew '%s' on '%s': unknown faction '%s'" % [crew.name, label, crew.faction])
			elif crew.rank:
				var ladder := _ladder_of(scenario, crew.faction if crew.faction else ship.faction)
				if crew.rank not in ladder:
					errors.append("crew '%s' on '%s': rank '%s' is not in its faction's ladder" % [
							crew.name, label, crew.rank])
	if scenario.waves:
		if not names.has(scenario.waves.faction):
			errors.append("waves: unknown faction '%s'" % scenario.waves.faction)
		for id in [scenario.waves.fighter_id, scenario.waves.carrier_id]:
			if content.get_kind(id) != &"ship":
				errors.append("waves: '%s' is not a ship" % id)
	return errors


## The rank ladder faction [param faction_name] uses in [param scenario]: its
## own, else the nearest above it (as Faction.get_ranks), else empty.
static func _ladder_of(scenario: Scenario, faction_name: String) -> PackedStringArray:
	var by_name := {}
	for f in scenario.factions:
		by_name[f.name] = f
	var seen := {}
	var n := faction_name
	while by_name.has(n) and not seen.has(n):
		seen[n] = true
		var f: ScenarioFaction = by_name[n]
		if not f.ranks.is_empty():
			return f.ranks
		n = f.parent
	return PackedStringArray()


## Every scene the scenario needs: its systems in order, then each kind of
## ship once. Loaded in the background before the world is built (Galaxy).
## Unknown content is left out; [method validate] reports it.
static func scene_paths(scenario: Scenario, content: ContentRegistry) -> PackedStringArray:
	var paths := PackedStringArray()
	var ids: Array[StringName] = []
	ids.append_array(scenario.systems)
	for ship in scenario.ships:
		ids.append(ship.content_id)
	if scenario.waves:
		ids.append_array([scenario.waves.fighter_id, scenario.waves.carrier_id])
	for id in ids:
		if not content.has(id):
			continue
		var path := content.path_of(id)
		if path not in paths:
			paths.append(path)
	return paths


## A new registry holding the scenario's factions. Assumes [method validate] passed.
static func build_factions(scenario: Scenario) -> FactionRegistry:
	var registry := FactionRegistry.new()
	# Parents first, whatever the listed order: create a faction once its
	# parent exists. Each pass creates at least one, or validate() would have
	# failed (an unknown parent), so this ends.
	var pending: Array[ScenarioFaction] = scenario.factions.duplicate()
	while not pending.is_empty():
		for f in pending.duplicate():
			var parent: Faction = null
			if f.parent:
				parent = registry.find_by_name(f.parent)
				if parent == null:
					continue
			var faction := registry.create(f.name, f.accept_players, f.accept_children, parent)
			if f.doctrine:
				faction.doctrine = f.doctrine.duplicate()
			faction.excluded_from_picture = f.excluded_from_picture
			faction.ranks = f.ranks.duplicate()
			pending.erase(f)
	# Relations by name become relations by faction ID, now that every ID exists.
	for f in scenario.factions:
		var faction := registry.find_by_name(f.name)
		for other_name: String in f.relations:
			faction.relations[registry.find_by_name(other_name).faction_id] = f.relations[other_name]
	return registry


## The scenarios a host may start a game from: [id, title] for each content
## ID of kind "scenario" in [param content], in the registry's order (the
## main menu's Game Type; title empty: its ID).
static func choices(content: ContentRegistry) -> Array:
	var out := []
	for id in content.ids(&"scenario"):
		var scenario := load(content.path_of(id)) as Scenario
		if scenario:
			out.append([id, scenario.title if not scenario.title.is_empty() else str(id)])
	return out


## Places the scenario's ships and crew, and its other objects (a jump gate).
## Returns the ships, in scenario order.
## [param systems] maps a system content ID to its node in the tree (a System,
## or anything with add_ship and add_station). [param peer_id] is the server's
## peer, which owns the NPCs' inputs. A ship's wings, then crew with a wing,
## go into its air group in [param air_groups] (the world's; none: not kept).
static func populate(scenario: Scenario, content: ContentRegistry, registry: FactionRegistry,
		systems: Dictionary, ids: WorldIds, peer_id: int, air_groups: AirGroups = null) -> Array[Ship]:
	var placed: Array[Ship] = []
	for entry in scenario.ships:
		var system: Node = systems.get(entry.system)
		if system == null:
			continue  # Its system failed to load (logged where it was loaded).
		var object := content.instantiate(entry.content_id) as SpaceObject
		if object == null:
			continue
		if entry.ship_name:
			object.name = entry.ship_name
		object.ship_id = ids.next_ship()
		object.position = entry.position
		object.rotation_degrees = entry.rotation_degrees
		object.excluded_from_picture = entry.excluded_from_picture
		object.invulnerable = entry.invulnerable
		object.survives_zero_hull = entry.loses_game
		if entry.rails_body != &"":
			var rails := object.get_component(OrbitRails) as OrbitRails
			if rails:
				rails.body_id = entry.rails_body  # Placed on its body as it enters the system.
				rails.offset = entry.rails_offset
			else:
				push_error("Scenario: %s has no OrbitRails to ride %s" % [entry.content_id, entry.rails_body])
		var near := _near_body(entry, system)
		if not near.is_empty():
			object.position = near.position + entry.position
		var ship := object as Ship
		if ship == null:  # An object that isn't a ship: a jump gate.
			system.add_object(object)
			var object_faction := registry.find_by_name(entry.faction)
			object.faction_id = object_faction.faction_id if object_faction else FactionRegistry.NO_FACTION
			continue
		if ship.is_station:
			system.add_station(ship)
		else:
			system.add_ship(ship)
		if not near.is_empty():
			ship.linear_velocity = near.velocity
		# Set after adding to the system: ships find the registry through Galaxy.
		var ship_faction := registry.find_by_name(entry.faction)
		ship.faction_id = ship_faction.faction_id if ship_faction else FactionRegistry.NO_FACTION
		for wing in entry.wings if air_groups else PackedStringArray():
			air_groups.add_wing(ship.ship_id, wing)
		for crew in entry.crew:
			spawn_crew(ship, crew, ship_faction, registry, ids, peer_id, air_groups)
		placed.append(ship)
	return placed


## Where [param entry]'s near_body is in [param system] as the world is built
## (this machine's tick: rails run on it too), and its velocity: {position,
## velocity}, or empty when it has none (or the system has no such body).
static func _near_body(entry: ScenarioShip, system: Node) -> Dictionary:
	if entry.near_body == &"":
		return {}
	var ephemeris: Ephemeris = (system as System).ephemeris if system is System else null
	if ephemeris == null or not ephemeris.valid or ephemeris.system.find(entry.near_body) == null:
		push_error("Scenario: %s's system has no body %s to start near" % [entry.content_id, entry.near_body])
		return {}
	var t := System.seconds_at(NetworkTime.tick)
	return {"position": ephemeris.position_of(entry.near_body, t),
			"velocity": ephemeris.velocity_of(entry.near_body, t)}


## Spawns [param crew] aboard [param ship] (through its crew spawner, so
## clients get it), in its faction or else [param ship_faction], seated at its
## console if it names one, and in its wing of [param ship]'s air group if it
## names one (and [param air_groups] is given). Also for ships made in play
## (WaveDirector). Returns the character, or null if none could be spawned.
static func spawn_crew(ship: Ship, crew: ScenarioCrew, ship_faction: Faction,
		registry: FactionRegistry, ids: WorldIds, peer_id: int, air_groups: AirGroups = null) -> Character:
	var faction := registry.find_by_name(crew.faction) if crew.faction else ship_faction
	var faction_id := faction.faction_id if faction else FactionRegistry.NO_FACTION
	var rank := maxi(0, faction.get_ranks().find(crew.rank)) if faction and crew.rank else 0
	var pilot := ship.spawn_crew(Character.pilot_data(crew.name, faction_id, peer_id, ids.next_pilot(),
			0, rank))
	if pilot == null:
		return null
	if faction:
		faction.add_member(pilot)
	if crew.wing and air_groups:
		air_groups.add(ship.ship_id, crew.wing, pilot.pilot_id)
		air_groups.tag(pilot)
	if not crew.console.is_empty():
		var console := ship.get_node_or_null(crew.console) as Console
		if console == null:
			Log.log(["Scenario: no console ", crew.console, " on ", ship.name], Log.MessageType.ERROR)
		else:
			console.occupy(pilot)
	return pilot
