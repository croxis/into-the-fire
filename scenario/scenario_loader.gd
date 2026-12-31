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
## The furthest a score between two factions may start from 0.
const SCORE_LIMIT := 100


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
	var by_name := {}
	for f in scenario.factions:
		parents[f.name] = f.parent
		by_name[f.name] = f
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
				# shares its parent's scores (Hostility).
				errors.append("faction '%s' has a relation with '%s', above or below it" % [f.name, other])
			elif absi(f.relations[other]) > SCORE_LIMIT:
				errors.append("faction '%s': relation with '%s' is %d, outside -%d..%d" % [
						f.name, other, f.relations[other], SCORE_LIMIT, SCORE_LIMIT])
			elif by_name[other].relations.get(f.name, f.relations[other]) != f.relations[other]:
				errors.append("factions '%s' and '%s' share one score, but list two" % [f.name, other])
		for other in f.locked_relations:
			if not f.relations.has(other):
				errors.append("faction '%s': its relation with '%s' is locked, but it has none" % [f.name, other])

	for f: String in scenario.undercover_starts:
		if not names.has(f):
			errors.append("undercover starts for unknown faction '%s'" % f)
		if content.get_kind(scenario.undercover_starts[f]) != &"ship":
			errors.append("undercover starts: '%s' is not a ship" % scenario.undercover_starts[f])
	if scenario.starting_money < 0:
		errors.append("starting money is below 0")
	for f in scenario.factions:
		if not f.rank_titles.is_empty() and f.rank_titles.size() != f.ranks.size():
			errors.append("faction '%s': %d rank titles for %d ranks" % [f.name, f.rank_titles.size(), f.ranks.size()])
		if f.starting_rank and f.starting_rank not in _ladder_of(scenario, f.name):
			errors.append("faction '%s': starting rank '%s' is not in its ladder" % [f.name, f.starting_rank])
		if f.any_craft_rank and (not f.military or f.any_craft_rank not in _ladder_of(scenario, f.name)):
			errors.append("faction '%s': any craft from rank '%s', but that is not in its ladder, or it is no military"
					% [f.name, f.any_craft_rank])
		if f.merit:
			var ladder := _ladder_of(scenario, f.name)
			for problem in f.merit.problems(ladder, maxi(0, ladder.find(f.starting_rank))):
				errors.append("faction '%s': %s" % [f.name, problem])
		if f.wing_rules:
			for problem in f.wing_rules.problems(_ladder_of(scenario, f.name), _crew_wings(scenario)):
				errors.append("faction '%s': %s" % [f.name, problem])
		if f.track < 0 or (f.track > 0 and not f.accept_players):
			errors.append("faction '%s': track %d, but it takes no players or is below 0" % [f.name, f.track])
		if f.track > 0 and scenario.factions.any(func(o: ScenarioFaction) -> bool: return o != f and o.track == f.track):
			errors.append("faction '%s': another has track %d too" % [f.name, f.track])
		for place in f.starts_at:
			if not scenario.ships.any(func(s: ScenarioShip) -> bool: return s.ship_name == place):
				errors.append("faction '%s': starts at '%s', which is not in the scenario" % [f.name, place])
		if f.starting_money < 0:
			errors.append("faction '%s': starting money is below 0" % f.name)
		if f.stipend < 0:
			errors.append("faction '%s': its stipend is below 0" % f.name)
		if f.stipend_from and (f.stipend_from == f.name or not scenario.factions.any(
				func(o: ScenarioFaction) -> bool: return o.name == f.stipend_from)):
			errors.append("faction '%s': its stipend comes from '%s', which is not another faction" % [f.name, f.stipend_from])
		elif f.stipend > 0 and f.stipend_from == "" and f.parent == "":
			errors.append("faction '%s': nobody gives its stipend" % f.name)
		if f.spend_allowance < 0 or f.spend_approval_over < 0:
			errors.append("faction '%s': a spending limit is below 0" % f.name)
	for id in scenario.systems:
		if not content.has(id):
			errors.append("unknown system '%s'" % id)
		elif content.get_kind(id) != &"system":
			errors.append("system '%s' is of kind '%s', not 'system'" % [id, content.get_kind(id)])
	for id in scenario.arena_systems + scenario.any_console_systems:
		if id not in scenario.systems:
			errors.append("rules for system '%s', which is not in the scenario's systems" % id)
	for id in scenario.claimed_systems:
		if id not in scenario.systems:
			errors.append("a claim to system '%s', which is not in the scenario's systems" % id)
		elif not names.has(scenario.claimed_systems[id]):
			errors.append("system '%s' is claimed by '%s', which is not a faction" % [id, scenario.claimed_systems[id]])
	for id in scenario.hyperspace_points:
		if id not in scenario.systems:
			errors.append("hyperspace point for system '%s', which is not in the scenario's systems" % id)

	var bodies := {}
	for body in scenario.bodies:
		if body.civilian_population < 0:
			errors.append("body '%s': civilian population is below 0" % body.body_id)
		if body.stock_hours < 0.0:
			errors.append("body '%s': stock hours are below 0" % body.body_id)
		if body.full_efficiency_population <= 1:
			errors.append("body '%s': full efficiency population must be over 1" % body.body_id)
		if bodies.has(body.body_id):
			errors.append("body '%s' has two economies" % body.body_id)
		bodies[body.body_id] = true

	var traded_at := {}  # Body ID -> the station trading for it: one, or its flows count twice.
	var leaders := {}  # Faction name -> the crew member leading it: one at most.
	var entries: Array[ScenarioShip] = scenario.ships.duplicate()
	var arrivals := {}
	for arrival in scenario.arrivals:
		var label := "arrival '%s'" % arrival.name
		if arrival.name.is_empty():
			errors.append("an arrival has no name")
		elif arrivals.has(arrival.name):
			errors.append("%s is listed twice" % label)
		arrivals[arrival.name] = true
		if arrival.every_seconds <= 0.0:
			errors.append("%s: comes every %d seconds" % [label, arrival.every_seconds])
		if arrival.limit < 0:
			errors.append("%s: its limit is below 0" % label)
		if arrival.beam_distance < 0.0:
			errors.append("%s: its distance from a beam is below 0" % label)
		if arrival.ship == null:
			errors.append("%s has no ship" % label)
			continue
		if arrival.ship.system != Zones.HYPERSPACE:
			errors.append("%s: comes to '%s', not hyperspace, where the beams are" % [label, arrival.ship.system])
		if arrival.ship.near_body != &"" or arrival.ship.rails_body != &"":
			errors.append("%s: near a body or on rails, but it comes off a beam" % label)
		if arrival.ship.crew.any(func(c: ScenarioCrew) -> bool: return c.leader):
			errors.append("%s: brings its faction's leader, every time" % label)
		if arrival.ship not in entries:
			entries.append(arrival.ship)  # Checked below as the scenario's own ships are.
	for ship in entries:
		var label := ship.ship_name if ship.ship_name else String(ship.content_id)
		if ship.economy_body != &"" and not bodies.has(ship.economy_body):
			errors.append("ship '%s': trades for body '%s', which has no economy in the scenario" % [
					label, ship.economy_body])
		elif traded_at.has(ship.economy_body):
			errors.append("ship '%s': body '%s' already trades at '%s'" % [label, ship.economy_body,
					traded_at[ship.economy_body]])
		elif ship.economy_body != &"":
			traded_at[ship.economy_body] = label
		var kind := content.get_kind(ship.content_id)
		if ship.operating_funds < 0:
			errors.append("ship '%s': operating funds are below 0" % label)
		if mini(ship.other_goods_target, mini(ship.grant_credits, ship.kept_credits)) < 0:
			errors.append("ship '%s': a grant, kept credits or target is below 0" % label)
		if ship.grant_credits > 0 and not scenario.factions.any(func(f: ScenarioFaction) -> bool:
				return f.name == ship.grant_from):
			errors.append("ship '%s': its grant comes from '%s', which is not a faction" % [label, ship.grant_from])
		for goods: Dictionary[StringName, int] in [ship.market_targets, ship.market_stock]:
			for id in goods:
				if not content.has(id) or content.get_kind(id) != &"good":
					errors.append("ship '%s': its market has '%s', which is not a good" % [label, id])
				elif goods[id] < 0:
					errors.append("ship '%s': its market has %d of '%s'" % [label, goods[id], id])
		for id in ship.hangar_stock:
			if content.get_kind(id) != &"ship":
				errors.append("ship '%s': its hangar holds '%s', which is not a ship" % [label, id])
			elif ship.hangar_stock[id] < 0:
				errors.append("ship '%s': its hangar holds %d of '%s'" % [label, ship.hangar_stock[id], id])
		for id in ship.hangar_covers:
			if not ship.hangar_stock.has(id):
				errors.append("ship '%s': a cover for '%s', which its hangar doesn't hold" % [label, id])
			if not names.has(ship.hangar_covers[id]):
				errors.append("ship '%s': a cover of unknown faction '%s'" % [label, ship.hangar_covers[id]])
		for id in ship.production_recipes:
			if not content.has(id) or content.get_kind(id) != &"recipe":
				errors.append("ship '%s': it makes '%s', which is not a recipe" % [label, id])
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
		if ship.is_its_post and (ship.near_body == &"" or kind != &"ship"):
			errors.append("ship '%s': a post needs a ship with a near_body" % label)
		if ship.home and not scenario.ships.any(func(s: ScenarioShip) -> bool: return s.ship_name == ship.home):
			errors.append("ship '%s': home '%s' is not one of the scenario's ships" % [label, ship.home])
		if ship.faction and not names.has(ship.faction):
			errors.append("ship '%s': unknown faction '%s'" % [label, ship.faction])
		if ship.crew.filter(func(c: ScenarioCrew) -> bool: return c.captain).size() > 1:
			errors.append("ship '%s': more than one captain" % label)
		var commanded := {}  # Wings with a wing commander.
		for crew in ship.crew:
			if crew.wing_commander:
				if crew.wing.is_empty():
					errors.append("crew '%s' on '%s': a wing commander in no wing" % [crew.name, label])
				elif commanded.has(crew.wing):
					errors.append("ship '%s': more than one wing commander in %s" % [label, crew.wing])
				commanded[crew.wing] = true
			if crew.leader:
				var led: String = crew.faction if crew.faction else ship.faction
				if leaders.has(led):
					errors.append("faction '%s': more than one leader ('%s' and '%s')" % [
							led, leaders[led], crew.name])
				leaders[led] = crew.name
			if crew.faction and not names.has(crew.faction):
				errors.append("crew '%s' on '%s': unknown faction '%s'" % [crew.name, label, crew.faction])
			elif crew.rank:
				var ladder := _ladder_of(scenario, crew.faction if crew.faction else ship.faction)
				if crew.rank not in ladder:
					errors.append("crew '%s' on '%s': rank '%s' is not in its faction's ladder" % [
							crew.name, label, crew.rank])
	for f in scenario.factions:
		if f.based_at.is_empty():
			if not f.fleet.is_empty():
				errors.append("faction '%s': has a fleet and no base" % f.name)
			continue
		if not scenario.ships.any(func(s: ScenarioShip) -> bool: return s.ship_name == f.based_at):
			errors.append("faction '%s': based at '%s', which is not in the scenario" % [f.name, f.based_at])
		for id in f.fleet:
			if content.get_kind(id) != &"ship" or f.fleet[id] < 0:
				errors.append("faction '%s': its fleet has %d of '%s'" % [f.name, f.fleet[id], id])
	if scenario.waves:
		if not names.has(scenario.waves.faction):
			errors.append("waves: unknown faction '%s'" % scenario.waves.faction)
		for id in [scenario.waves.fighter_id, scenario.waves.carrier_id]:
			if content.get_kind(id) != &"ship":
				errors.append("waves: '%s' is not a ship" % id)
	return errors


## The wings the scenario's crews fly in, those of ships that arrive later too.
static func _crew_wings(scenario: Scenario) -> PackedStringArray:
	var out := PackedStringArray()
	for ship: ScenarioShip in scenario.ships + scenario.arrivals.map(func(a: ScenarioArrival) -> ScenarioShip: return a.ship):
		for crew in ship.crew if ship else []:
			if crew.wing and crew.wing not in out:
				out.append(crew.wing)
	return out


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
	for arrival in scenario.arrivals:
		ids.append(arrival.ship.content_id)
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
				faction.doctrine = f.doctrine.duplicate(true)  # Its patrols too
			faction.excluded_from_picture = f.excluded_from_picture
			faction.ranks = f.ranks.duplicate()
			faction.rank_titles = f.rank_titles.duplicate()
			faction.description = f.description
			faction.military = f.military
			faction.starting_rank = f.starting_rank
			faction.any_craft_rank = f.any_craft_rank
			faction.merit_rules = f.merit.duplicate() if f.merit else null
			faction.wing_rules = f.wing_rules.duplicate() if f.wing_rules else null
			faction.track = f.track
			faction.starts_with_own = f.starts_with_own
			faction.first_steps = f.first_steps
			pending.erase(f)
	# Relations by name become scores by faction ID, now that every ID exists.
	for f in scenario.factions:
		var faction := registry.find_by_name(f.name)
		for other_name: String in f.relations:
			registry.set_score(faction, registry.find_by_name(other_name), f.relations[other_name])
		for other_name in f.locked_relations:
			registry.lock(faction, registry.find_by_name(other_name))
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


## The scenario's ships, stations and gates as records (ObjectRecord), in
## scenario order, with no scene tree: what WorldSpawner builds nodes from, as
## a save's records will be. Assumes [method validate] passed. Object and pilot
## IDs come from [param ids], in scenario order. A near_body start becomes a
## place and velocity in the zone's frame, from that system's Ephemeris in
## [param ephemerides] (system content ID -> Ephemeris) at [param tick].
static func to_records(scenario: Scenario, content: ContentRegistry, registry: FactionRegistry,
		ids: WorldIds, ephemerides := {}, tick: float = NetworkTime.tick) -> Array[ObjectRecord]:
	var records: Array[ObjectRecord] = []
	for entry in scenario.ships:
		records.append(entry_record(entry, content, registry, ids, ephemerides, tick))
	for i in records.size():  # Now every home has its ID, whichever comes first.
		if scenario.ships[i].home:
			var record := records[i]
			record.ownership = ShipOwnership.resolve(record.ownership, record.faction_id)
			for other in records:
				if other.name == scenario.ships[i].home:
					record.ownership.home_id = other.object_id
	return records


## One [param entry] of a scenario as a record, with new IDs (see to_records);
## also for a ship made in play (WorldBuilder.place_arrival).
static func entry_record(entry: ScenarioShip, content: ContentRegistry, registry: FactionRegistry,
		ids: WorldIds, ephemerides := {}, tick: float = NetworkTime.tick) -> ObjectRecord:
	var record := ObjectRecord.new()
	# Every entry takes its IDs, built or not: one whose system fails to load
	# (WorldSpawner leaves it out) leaves a gap, never a shift.
	record.object_id = ids.next_ship()
	record.kind = content.get_kind(entry.content_id)
	record.content_id = entry.content_id
	record.name = entry.ship_name
	record.system = entry.system
	var faction := registry.find_by_name(entry.faction)
	record.faction_id = faction.faction_id if faction else FactionRegistry.NO_FACTION
	record.invulnerable = entry.invulnerable
	record.survives_zero_hull = entry.loses_game
	record.excluded_from_picture = entry.excluded_from_picture
	record.wings = entry.wings.duplicate()
	record.motion = ObjectRecord.Motion.new()
	record.motion.position = entry.position
	record.motion.basis = Basis.from_euler(entry.rotation_degrees * PI / 180.0)
	if entry.rails_body != &"":
		record.rails = ObjectRecord.Rails.new()
		record.rails.body_id = entry.rails_body  # Placed on its body as it enters the system.
		record.rails.offset = entry.rails_offset
	# A system that isn't here (it failed to load) is built without its ships.
	var near := _near_body(entry, ephemerides[entry.system], tick) if ephemerides.has(entry.system) else {}
	if not near.is_empty():
		record.motion.position = near.position + entry.position
		record.motion.linear_velocity = near.velocity
		if entry.is_its_post:
			record.post = ShipPost.at(entry.system, entry.near_body, entry.position)
	for crew in entry.crew:
		var crew_rec := crew_record(crew, faction, registry, ids)
		if crew.wing:
			crew_rec.wing_carrier_id = record.object_id  # Its wing is in this ship's air group.
		record.crew.append(crew_rec)
		if crew.leader:
			var led := registry.get_by_id(crew_rec.faction_id)
			if led:
				led.leader_id = crew_rec.pilot_id  # Members and leaders are pilot IDs (Economy).
		if crew.captain:
			record.ownership = ShipOwnership.for_faction(record.faction_id)
			record.ownership.captain_pilot_id = crew_rec.pilot_id
	return record


## [param crew] as a record, with a new pilot ID from [param ids]: in its own
## faction, else [param ship_faction]; its rank's place in that faction's ladder.
static func crew_record(crew: ScenarioCrew, ship_faction: Faction, registry: FactionRegistry,
		ids: WorldIds) -> ObjectRecord.Crew:
	var faction := registry.find_by_name(crew.faction) if crew.faction else ship_faction
	var record := ObjectRecord.Crew.new()
	record.pilot_id = ids.next_pilot()
	record.name = crew.name
	record.faction_id = faction.faction_id if faction else FactionRegistry.NO_FACTION
	record.rank = maxi(0, faction.get_ranks().find(crew.rank)) if faction and crew.rank else 0
	record.wing = crew.wing
	record.wing_commander = crew.wing_commander
	record.seat = crew.console
	return record


## Places the scenario's ships and crew, and its other objects (a jump gate).
## Returns the ships, in scenario order.
## [param systems] maps a system content ID to its node in the tree (a System,
## or anything with add_ship and add_station). [param peer_id] is the server's
## peer, which owns the NPCs' inputs. A ship's wings, then crew with a wing,
## go into its air group in [param air_groups] (the world's; none: not kept).
static func populate(scenario: Scenario, content: ContentRegistry, registry: FactionRegistry,
		systems: Dictionary, ids: WorldIds, peer_id: int, air_groups: AirGroups = null) -> Array[Ship]:
	# Through records (to_records, then WorldSpawner), the path a save takes too.
	var records := to_records(scenario, content, registry, ids, WorldSpawner.ephemerides_of(systems))
	var placed: Array[Ship] = []
	for object in WorldSpawner.spawn_all(records, systems, content, registry, peer_id, air_groups):
		if object is Ship:
			placed.append(object)
	return placed


## Where [param entry]'s near_body is at [param tick] (as the world is built:
## this machine's tick, which rails run on too) by its system's
## [param ephemeris], and its velocity: {position, velocity}, or empty when it
## has none (or the system has no such body).
static func _near_body(entry: ScenarioShip, ephemeris: Ephemeris, tick: float) -> Dictionary:
	if entry.near_body == &"":
		return {}
	if ephemeris == null or not ephemeris.valid or ephemeris.system.find(entry.near_body) == null:
		push_error("Scenario: %s's system has no body %s to start near" % [entry.content_id, entry.near_body])
		return {}
	var t := System.seconds_at(tick)
	return {"position": ephemeris.position_of(entry.near_body, t),
			"velocity": ephemeris.velocity_of(entry.near_body, t)}


## Spawns [param crew] aboard [param ship] (through its crew spawner, so
## clients get it), in its faction or else [param ship_faction], seated at its
## console if it names one, and in its wing of [param ship]'s air group if it
## names one (and [param air_groups] is given). Also for ships made in play
## (WaveDirector). Returns the character, or null if none could be spawned.
static func spawn_crew(ship: Ship, crew: ScenarioCrew, ship_faction: Faction,
		registry: FactionRegistry, ids: WorldIds, peer_id: int, air_groups: AirGroups = null) -> Character:
	var record := crew_record(crew, ship_faction, registry, ids)
	if crew.wing:
		record.wing_carrier_id = ship.ship_id  # Its wing is in this ship's air group.
	return WorldSpawner.spawn_crew(ship, record, registry, peer_id, air_groups)
