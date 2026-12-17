extends GutTest
## Hostility between a pilot and a ship in an arena (System.arena: Ran in PvP;
## owner, 2026-12-16): the wings of one carrier's air group fight each other,
## NPC or player alike. A ship's wing is its fighter pilot's
## (Character.wing_carrier_id, wing). Carriers, stations and their staff are in
## no wing: neutral to all of them, as Babylon 5 was to its wing factions.

var galaxy: Galaxy
var system: System
var b5: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)


func _ship(id: StringName, capital := false) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = b5.faction_id
	ship.is_capital = capital
	return ship


## A Babylon 5 pilot in [param wing] of carrier 7's air group (empty: none)
## aboard [param ship] (a new Starfury if null).
func _pilot(wing: String, ship: Ship = null, carrier_id := 7) -> Character:
	if ship == null:
		ship = _ship(&"b5:aurora_starfury")
	var c := ship.spawn_crew(Character.pilot_data("P", b5.faction_id, 0, galaxy.ids.next_pilot()))
	if wing:
		c.wing_carrier_id = carrier_id
		c.wing = wing
	return c


func test_wings_of_one_air_group_are_rivals_in_an_arena_only() -> void:
	var me := _pilot("Alpha Wing")
	var them := _pilot("Beta Wing").current_ship
	assert_true(Hostility.hostile_to(me, them, true), "another wing, in an arena")
	assert_false(Hostility.hostile_to(me, them, false), "outside one, one side")


func test_my_own_wing_is_no_rival() -> void:
	var me := _pilot("Alpha Wing")
	assert_false(Hostility.hostile_to(me, _pilot("Alpha Wing").current_ship, true))


func test_wings_of_different_air_groups_are_no_rivals() -> void:
	# The arena rule is within one air group; between carriers, relations decide.
	var me := _pilot("Alpha Wing")
	assert_false(Hostility.hostile_to(me, _pilot("Beta Wing", null, 8).current_ship, true))


func test_pilots_in_no_wing_and_carriers_are_no_rivals() -> void:
	var me := _pilot("Alpha Wing")
	assert_false(Hostility.hostile_to(me, _pilot("").current_ship, true), "a fighter in no wing")
	assert_false(Hostility.hostile_to(_pilot(""), _pilot("Beta Wing").current_ship, true),
			"a pilot in no wing (Babylon 5's staff)")
	var carrier := _ship(&"b5:hyperion", true)
	_pilot("Beta Wing", carrier)  # Docked aboard: the carrier is still no wing's.
	assert_false(Hostility.hostile_to(me, carrier, true), "a carrier with a Beta pilot aboard")


func test_relations_still_count() -> void:
	var narn := galaxy.factions.create("Narn Regime")
	b5.relations[narn.faction_id] = -5
	var enemy := _ship(&"b5:aurora_starfury")
	enemy.faction_id = narn.faction_id
	assert_true(Hostility.hostile_to(_pilot(""), enemy, false))
	assert_false(Hostility.hostile_to(null, enemy, false), "no pilot")
