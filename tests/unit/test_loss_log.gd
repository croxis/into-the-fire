extends GutTest
## What the server's log says of a destroyed ship (#101): which ship, where, who was
## aboard and what destroyed it. A playtest's log had no word of how a player's flight ended.

const STARFURY := &"b5:aurora_starfury"
const RAIDER := &"b5:raider_fighter"

var galaxy: Galaxy
var system: System
var earthforce: Faction
var raiders: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	earthforce = galaxy.factions.create("Earthforce", true)
	raiders = galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, earthforce, -30)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


## A pilot in a ship of their own: a player, or an NPC.
func _pilot(who: String, side: Faction, content_id: StringName, player := false) -> Character:
	var ship: Ship = Content.instantiate(content_id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.position = Vector3(0, 0, 20_000 * ship.ship_id)
	system.add_ship(ship)
	ship.faction_id = side.faction_id
	var player_id := 0
	if player:
		var players: Players = galaxy.get_node("Players")
		players.check_player(who, "pw", multiplayer.get_unique_id())
		player_id = (players.get_node(who) as Player).player_id
	return ship.spawn_crew(Character.pilot_data(who, side.faction_id,
			multiplayer.get_unique_id() if player else 0, galaxy.ids.next_pilot(), player_id, 0))


func _hit(target: Ship, by: Character, damage: float) -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, damage, by.current_ship)
	shot.sign(by)
	target.take_shot(damage, shot)


func test_it_names_the_ship_the_place_and_who_was_aboard() -> void:
	var ship := _pilot("Ann", earthforce, STARFURY, true).current_ship
	var said := ship.loss_report()
	assert_string_contains(said, "%s #%d" % [ship.name, ship.ship_id])
	assert_string_contains(said, "Earthforce")
	assert_string_contains(said, "epsilon")
	assert_string_contains(said, "Ann (player)")


func test_it_names_everyone_who_shot_it_most_damage_first() -> void:
	var ship := _pilot("Ann", earthforce, STARFURY, true).current_ship
	var wingman := _pilot("Bob", earthforce, STARFURY, true)
	var raider := _pilot("Raider 1", raiders, RAIDER)
	_hit(ship, wingman, 1)  # On its own side: nobody's pay, but it counts here.
	_hit(ship, raider, 5)
	_hit(ship, raider, 2)
	var said := ship.loss_report()
	assert_string_contains(said, "7 by Raider 1 in %s #%d (Raiders)" % [
			raider.current_ship.name, raider.current_ship.ship_id])
	assert_string_contains(said, "1 by Bob (player) in ")
	assert_lt(said.find("Raider 1"), said.find("Bob"), said)


func test_a_shooter_gone_since_is_still_named() -> void:
	var ship := _pilot("Ann", earthforce, STARFURY, true).current_ship
	var raider := _pilot("Raider 1", raiders, RAIDER)
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, 5, raider.current_ship)
	shot.sign(raider)
	raider.current_ship.free()
	ship.take_shot(5, shot)
	assert_string_contains(ship.loss_report(), "5 by Raider 1 (Raiders)")


func test_it_says_what_else_destroyed_it() -> void:
	var ship := _pilot("Ann", earthforce, STARFURY, true).current_ship
	assert_string_contains(ship.loss_report("it touched the jump vortex"), "it touched the jump vortex")
	assert_string_contains(ship.loss_report(), "no cause recorded")


func test_a_full_ship_lists_its_players_and_counts_the_rest() -> void:
	var ship := _pilot("Ann", earthforce, &"b5:hyperion", true).current_ship
	for i in 8:
		ship.spawn_crew(Character.pilot_data("Crew %d" % i, earthforce.faction_id, 0, galaxy.ids.next_pilot()))
	var said := ship.loss_report()
	assert_string_contains(said, "Ann (player)")
	assert_string_contains(said, "8 NPCs")


func test_an_object_that_is_no_ship_is_reported_too() -> void:
	var gate: SpaceObject = autofree(SpaceObject.new())
	gate.name = "Gate"
	gate.ship_id = 7
	assert_string_contains(gate.loss_report(), "Gate #7")
