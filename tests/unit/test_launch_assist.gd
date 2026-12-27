extends GutTest
## Flight assist after a launch (owner, 2026-12-27): a player's ship gets autospin at
## once and autobreak once clear of the bay, unless they switched the option off. The
## presses go in the player's own input record, so the server and the prediction agree.
## These tests change the player's real config (PlayerConfig), so they put it back.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ea: Faction
var _had_key := false
var _was: Variant


func before_each() -> void:
	_had_key = PlayerConfig.has_section_key(LaunchAssist.SECTION, LaunchAssist.KEY)
	_was = PlayerConfig.get_config(LaunchAssist.SECTION, LaunchAssist.KEY, true)
	if _had_key:
		PlayerConfig.erase_section_key(LaunchAssist.SECTION, LaunchAssist.KEY)
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func after_each() -> void:
	if _had_key:
		PlayerConfig.set_config(LaunchAssist.SECTION, LaunchAssist.KEY, _was)
	elif PlayerConfig.has_section_key(LaunchAssist.SECTION, LaunchAssist.KEY):
		PlayerConfig.erase_section_key(LaunchAssist.SECTION, LaunchAssist.KEY)


func _carrier(id := &"b5:hyperion") -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	return ship


## The Starfury the player on this machine (or an NPC) launches in from [param carrier].
func _launch(carrier: Ship, player := true) -> Ship:
	var data := Character.pilot_data("Ann", ea.faction_id, 1 if player else 0, galaxy.ids.next_pilot(),
			7 if player else 0)
	var pilot: Character = carrier.get_node("CrewMultiplayerSpawner").spawn(data)
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "")
	return system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]


func _helm(ship: Ship) -> HelmCapability:
	return ship._helms()[0]


func _pilot(ship: Ship) -> Character:
	return ship.get_crew()[0]


func test_on_by_default_and_kept_in_the_config() -> void:
	assert_true(LaunchAssist.wanted())
	LaunchAssist.set_wanted(false)
	assert_false(LaunchAssist.wanted())


func test_a_launched_player_gets_autospin_then_autobreak_once_clear() -> void:
	var fighter := _launch(_carrier())
	await Ticks.run(2, 1)
	assert_true(_helm(fighter).autospin, "at once")
	assert_false(_helm(fighter).autobreak, "still in the bay: it would stop there")
	fighter.place(Transform3D(Basis(), Vector3(0, 5000, 0)))  # No hull in its way; only its motion counts.
	fighter.linear_velocity = Vector3(0, 0, -300)
	await Ticks.run(20, 3)
	assert_false(_helm(fighter).autobreak, "100 m out")
	await Ticks.run(15, 23)
	assert_true(_helm(fighter).autobreak, "clear")
	assert_null(_pilot(fighter).launch_assist, "done: the switches are the pilot's")
	_helm(fighter).toggle_autobreak()
	await Ticks.run(5, 38)
	assert_false(_helm(fighter).autobreak, "switched off again, it stays off")


func test_moving_along_with_its_carrier_is_not_leaving_it() -> void:
	var carrier := _carrier()
	carrier.linear_velocity = Vector3(0, 0, -600)
	var fighter := _launch(carrier)
	await Ticks.run(40, 1)
	assert_false(_helm(fighter).autobreak, "400 m on, but still in the bay")


func test_switched_off_a_launch_changes_nothing() -> void:
	LaunchAssist.set_wanted(false)
	var fighter := _launch(_carrier())
	fighter.linear_velocity = Vector3(0, 0, -300)
	await Ticks.run(40, 1)
	assert_false(_helm(fighter).autospin)
	assert_false(_helm(fighter).autobreak)


func test_npc_launches_are_as_before() -> void:
	var fighter := _launch(_carrier(), false)
	assert_null(_pilot(fighter).launch_assist)
	await Ticks.run(3, 1)
	assert_false(_helm(fighter).autospin)
	assert_false(_helm(fighter).autobreak)


func test_only_a_launch_brings_it_and_no_other_client_hears_of_it() -> void:
	var carrier := _carrier()
	var fighter := _launch(carrier)
	var pilot := _pilot(fighter)
	assert_not_null(pilot.launch_assist)
	pilot.launch_assist = null
	pilot.restore(pilot.serialize())
	assert_null(pilot.launch_assist, "not after a jump, a dock, a respawn or a rejoin")
	pilot.player_connected = false
	pilot.tell_launched(carrier)
	assert_null(pilot.launch_assist, "nobody there to tell")


func test_a_carrier_on_rails_counts_as_moving_where_a_client_draws_it() -> void:
	# Babylon 5 does 2.3 km/s on its rails: read as still, a ship in its bay would seem
	# 150 m clear within 4 ticks.
	var ran := Content.instantiate(&"b5:ran") as System
	add_child_autofree(ran)
	var station := Content.instantiate(&"b5:babylon_5") as Ship
	(station.get_component(OrbitRails) as OrbitRails).body_id = &"babylon_5"
	station.ship_id = 77
	ran.add_station(station)
	station.snapshots._drawn = true  # As on a client, with no snapshot velocity to go by.
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	ran.add_ship(fighter)
	fighter.linear_velocity = station.motion_velocity()
	assert_gt(fighter.linear_velocity.length(), 1000.0)
	var assist := LaunchAssist.new(77)
	for i in 30:
		assert_false(assist.presses(_helm(fighter), fighter, 1.0 / 60, false, false)[1], "in the bay still")


func test_a_switch_the_pilot_presses_first_is_theirs() -> void:
	var fighter := _launch(_carrier())
	var assist := LaunchAssist.new(0)
	var helm := _helm(fighter)
	assert_eq(assist.presses(helm, fighter, 0.0, true, true), [true, true] as Array[bool], "one press each, not two")
	assert_true(assist.is_done())
	helm.autospin = true
	assert_eq(LaunchAssist.new(0).presses(helm, fighter, 0.0, false, false), [false, false] as Array[bool],
			"on already: a press would switch it off")


func test_hands_off_from_babylon_5_it_stops_clear_and_unhurt() -> void:
	var station := _carrier(&"b5:babylon_5")
	var fighter := _launch(station)
	var hull: int = fighter.health
	var from := Vector3.INF
	for i in 60:
		for arm in station.find_children("CobraBayArm*", "", true, false):
			arm.update_to(i * 30)
		if from == Vector3.INF and not fighter.freeze:
			from = fighter.global_position
		await Ticks.run(30, i * 30, 4)
	assert_ne(from, Vector3.INF, "let go of")
	assert_true(_helm(fighter).autobreak)
	assert_lt(fighter.linear_velocity.length(), 1.0, "stopped")
	assert_gt(fighter.global_position.distance_to(from), LaunchAssist.CLEAR, "clear of its arm")
	assert_eq(fighter.health, hull, "nothing hit it")
	gut.p("stopped %.0f m from its arm" % fighter.global_position.distance_to(from))


func test_the_options_menu_has_the_switch() -> void:
	var menu: Control = preload("res://ui/main_menu/main_menu.tscn").instantiate()
	autofree(menu)
	var button := menu.find_child("CheckButtonFlightAssist", true, false) as CheckButton
	assert_not_null(button)
	assert_true(button.toggled.is_connected(menu._on_check_button_flight_assist_toggled))
	menu._on_check_button_flight_assist_toggled(false)
	assert_false(LaunchAssist.wanted())
