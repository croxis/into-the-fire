extends GutTest
## Docking: a ship entering a carrier's dock area (server only) hands its crew
## to the carrier and is freed. The crew must come through the carrier's own
## CrewMultiplayerSpawner, as for respawns and launches: a reparented character
## is not tracked by any spawner, so clients would keep it on the freed ship
## (despawned with it) and never see it aboard the carrier.

var galaxy: Galaxy
var system: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)


func _fighter_with_pilot(pilot_name: String) -> Ship:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(fighter)
	fighter.spawn_crew(Character.pilot_data(pilot_name, 0, 0, galaxy.ids.next_pilot()))
	return fighter


func _crew_names(ship: Ship) -> Array:
	return ship.get_crew().filter(func(c: Character) -> bool: return not c.is_queued_for_deletion()) \
			.map(func(c: Character) -> String: return String(c.name))


func test_docked_crew_are_spawned_aboard_not_moved() -> void:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	system.add_ship(carrier)
	var fighter := _fighter_with_pilot("Alpha 1")
	var old_pilot: Character = fighter.get_crew()[0]
	DockingPolicy.try_dock(carrier, fighter)
	assert_has(_crew_names(carrier), "Alpha 1", "aboard the carrier")
	var aboard: Character = carrier.get_crew().filter(
			func(c: Character) -> bool: return String(c.name) == "Alpha 1")[0]
	assert_ne(aboard, old_pilot, "a new character from the carrier's spawner, not the old one moved")
	assert_eq(aboard.pilot_id, old_pilot.pilot_id, "the same pilot")
	assert_true(fighter.is_queued_for_deletion(), "the docked ship goes, and its crew with it")


func test_a_full_carrier_turns_a_ship_away() -> void:
	# The crew who didn't fit used to be freed with their ship.
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	system.add_ship(carrier)
	carrier.get_node("Crew").max_crew = carrier.get_crew().size()  # Full.
	var fighter := _fighter_with_pilot("Alpha 2")
	DockingPolicy.try_dock(carrier, fighter)
	assert_false(fighter.is_queued_for_deletion(), "it stays outside")
	assert_eq(_crew_names(fighter), ["Alpha 2"], "with its pilot")
	assert_does_not_have(_crew_names(carrier), "Alpha 2")


# Flying in (owner, 2026-11-28: ships fly into a bay slowly and they are in) --

const Ticks := preload("res://tests/unit/ticks.gd")


func _factions() -> Dictionary:
	var ea := galaxy.factions.create("Earth Alliance")
	var aircrew := galaxy.factions.create("Aircrew", true, false, ea)
	var narn := galaxy.factions.create("Narn Regime")
	return {"ea": ea, "aircrew": aircrew, "narn": narn}


func _hyperion(faction: Faction) -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	system.add_ship(carrier)
	carrier.faction_id = faction.faction_id
	return carrier


## A crewed fighter of [param faction] in [param carrier]'s bay, moving at
## [param speed] m/s relative to it: the bay it was cleared for (deck control),
## else the first when every bay is taken.
func _in_bay(carrier: Ship, faction: Faction, speed: float) -> Ship:
	var fighter := _fighter_with_pilot("Alpha 1")
	fighter.faction_id = faction.faction_id
	var lane := carrier.deck.request_dock(fighter)
	var bay := (lane if lane else carrier.deck.lanes()[0]).get_child(0) as Node3D
	fighter.place(Transform3D(Basis(), bay.global_position))  # In Jolt at once (Ship.place).
	fighter.linear_velocity = carrier.linear_velocity + Vector3(0, 0, speed)
	return fighter


func test_the_policy_says_who_may_dock() -> void:
	var f := _factions()
	var carrier := _hyperion(f.ea)
	assert_eq(DockingPolicy.refusal(carrier, _in_bay(carrier, f.aircrew, 5.0)), "", "own side, slow")
	assert_ne(DockingPolicy.refusal(carrier, _in_bay(carrier, f.aircrew, 80.0)), "", "too fast")
	assert_eq(DockingPolicy.refusal(carrier, _in_bay(carrier, f.narn, 5.0)), "", "another side, not hostile (Q6)")
	galaxy.factions.set_score(f.narn, f.ea, -30)
	assert_string_contains(DockingPolicy.request_refusal(carrier, _in_bay(carrier, f.narn, 5.0)), "hostile")
	assert_ne(DockingPolicy.refusal(carrier, _hyperion(f.ea)), "", "a capital ship doesn't dock")
	assert_ne(DockingPolicy.refusal(carrier, carrier), "", "not into itself")
	carrier.accepts_docking = false
	assert_ne(DockingPolicy.refusal(carrier, _in_bay(carrier, f.aircrew, 5.0)), "", "the carrier turns ships away")


func test_speed_is_relative_to_the_carrier() -> void:
	var f := _factions()
	var carrier := _hyperion(f.ea)
	carrier.linear_velocity = Vector3(0, 0, -200)
	var fighter := _in_bay(carrier, f.aircrew, 5.0)  # 195 m/s, but 5 m/s faster than the carrier.
	assert_eq(DockingPolicy.refusal(carrier, fighter), "")


func test_flying_in_slowly_docks() -> void:
	var f := _factions()
	var carrier := _hyperion(f.ea)
	var fighter := _in_bay(carrier, f.aircrew, 2.0)
	await Ticks.run(20)
	assert_true(not is_instance_valid(fighter) or fighter.is_queued_for_deletion(), "docked")
	assert_has(_crew_names(carrier), "Alpha 1")


func test_flying_in_fast_does_not_until_it_slows() -> void:
	var f := _factions()
	var carrier := _hyperion(f.ea)
	var fighter := _in_bay(carrier, f.aircrew, 0.0)
	fighter.linear_velocity = Vector3(0, 0, 60.0)  # Through the bay at 60 m/s.
	fighter.freeze = true  # Held where it is, so it stays inside while it's "fast".
	await Ticks.run(20)
	assert_false(fighter.is_queued_for_deletion(), "too fast to dock")
	fighter.linear_velocity = Vector3(0, 0, 3.0)
	await Ticks.run(20)
	assert_true(not is_instance_valid(fighter) or fighter.is_queued_for_deletion(),
			"docked once slow, while still inside")


# Too big for the bay (owner, 2026-12-28: refused, not left to jam against the hull) --

func _craft(content_id: StringName, faction: Faction) -> Ship:
	var ship: Ship = Content.instantiate(content_id)
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	return ship


func test_a_craft_wider_than_the_bays_is_refused() -> void:
	# A cargo shuttle is 24 m wide, a Hyperion's bays 22: every one sent there jammed.
	var f := _factions()
	var carrier := _hyperion(f.ea)
	carrier.place(Transform3D(Basis(Vector3(1, 2, 3).normalized(), 1.0), Vector3(5000, 0, 0)))
	var shuttle := _craft(&"b5:ea_shuttle_cargo", f.ea)
	assert_eq(DockingPolicy.request_refusal(carrier, shuttle), "too big for a bay", "told when it asks")
	assert_eq(DockingPolicy.refusal(carrier, shuttle, carrier.deck.request_dock(shuttle)), "too big for a bay")
	assert_false(DockingPolicy.bring_aboard(carrier, shuttle), "nor without asking: it could not fly out again")
	assert_eq(DockingPolicy.request_refusal(carrier, _craft(&"b5:aurora_starfury", f.ea)), "", "a fighter fits")


func test_a_craft_is_sent_home_to_a_carrier_it_fits() -> void:
	# An absent player's shuttle (AbsentPlayers) beside a Hyperion, with a station farther off.
	var f := _factions()
	var hyperion := _hyperion(f.ea)
	hyperion.ship_id = galaxy.ids.next_ship()
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	system.add_station(station)
	station.faction_id = f.ea.faction_id
	station.place(Transform3D(Basis(), Vector3(0, 0, 50_000)))
	var shuttle := _craft(&"b5:ea_shuttle_cargo", f.ea)
	var pilot := shuttle.spawn_crew(Character.pilot_data("Beta 1", f.ea.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(system.nearest_carrier_for(pilot, shuttle, true), station)
	pilot.wing_carrier_id = hyperion.ship_id
	assert_eq(system.nearest_carrier_for(pilot, shuttle, true), station, "even from the Hyperion's own air group")
	assert_eq(system.nearest_carrier_for(pilot, shuttle), hyperion, "a respawn brings no craft")


func test_a_cargo_shuttle_fits_the_other_carriers_bays() -> void:
	var f := _factions()
	var shuttle := _craft(&"b5:ea_shuttle_cargo", f.ea)
	for id: StringName in [&"b5:raider_carrier", &"b5:ea_trade_station", &"b5:babylon_5"]:
		var carrier: Ship = Content.instantiate(id)
		if carrier.is_station:
			system.add_station(carrier)
		else:
			system.add_ship(carrier)
		carrier.faction_id = f.ea.faction_id
		assert_eq(DockingPolicy.request_refusal(carrier, shuttle), "", id)
