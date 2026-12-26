extends RefCounted
## Builds the pieces of a small world that most tests start from: a galaxy, a system, ships,
## stations and who is aboard. Each piece is real (its scene, with an ID from the galaxy) but
## bare: no scenario, no crew and no money. A test adds what it is about itself, so that it
## stays in sight there.
##
##   const Build := preload("res://tests/unit/build.gd")
##   galaxy = Build.galaxy(self)
##   system = Build.system(galaxy, "Here")
##   var fury := Build.starfury(galaxy, system, ea, Vector3(1000, 0, 0))
##
## Move a test file to these when you change it for something else (documentation/testing.md).

const STARFURY := &"b5:aurora_starfury"
const TRADE_STATION := &"b5:ea_trade_station"


## An empty galaxy, freed when [param test] ends.
static func galaxy(test: GutTest) -> Galaxy:
	var g: Galaxy = preload("res://Galaxy.tscn").instantiate()
	test.add_child_autofree(g)
	return g


## A system called [param title], at [param point] in hyperspace. [param gate]: with a jump gate, "Gate".
static func system(world: Galaxy, title: String, point := Vector3.ZERO, gate := false) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.display_name = title
	s.hyperspace_point = point
	world.zones.add_system(s)
	if gate:
		var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
		g.ship_id = world.ids.next_ship()
		g.name = "Gate"
		s.add_object(g)
	return s


## A ship with nobody aboard. [param side] may be null (no faction).
static func ship(world: Galaxy, where: System, id: StringName, side: Faction, at := Vector3.ZERO) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = world.ids.next_ship()
	where.add_ship(s)
	return _settle(s, side, at)


static func starfury(world: Galaxy, where: System, side: Faction, at := Vector3.ZERO) -> Ship:
	return ship(world, where, STARFURY, side, at)


## A station called [param title]. Its market is closed and its fund empty.
static func station(world: Galaxy, where: System, title: String, side: Faction, at := Vector3.ZERO,
		id := TRADE_STATION) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = world.ids.next_ship()
	s.name = title
	where.add_station(s)
	return _settle(s, side, at)


## An NPC aboard [param aboard], in its faction. Not at a console, unless the ship seats its crew itself.
static func npc(world: Galaxy, aboard: Ship, who: String, rank := 0) -> Character:
	return aboard.spawn_crew(Character.pilot_data(who, aboard.faction_id, 0, world.ids.next_pilot(), 0, rank))


## A player, registered with the galaxy as after a login, at the helm of [param aboard] and in its faction.
static func player(world: Galaxy, aboard: Ship, who: String, rank := 0) -> Character:
	var players: Players = world.get_node("Players")
	var peer := world.multiplayer.get_unique_id()
	players.check_player(who, "pw", peer)
	var c: Character = aboard.spawn_crew(Character.pilot_data(who, aboard.faction_id, peer,
			world.ids.next_pilot(), (players.get_node(who) as Player).player_id, rank))
	if c.current_console == null:
		ShipLaunch.helm_console(aboard).occupy(c)
	return c


## Its side and place, once it is in the tree. place() and not position: physics knows it at once.
static func _settle(s: Ship, side: Faction, at: Vector3) -> Ship:
	if side:
		s.faction_id = side.faction_id
	s.place(Transform3D(Basis(), at))
	return s
