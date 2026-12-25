extends GutTest
## Hangars slice 5 (#48; owner 2026-12-21): a ship based at a hangar that is
## lost is replaced by its home base, which pays once; replacements take a
## fixed time each and come one at a time, and the lost ship's space stays kept
## until its replacement is in. Stored ships are repaired over time, paid by
## their home base (a private ship: its owner). With no money in the paying
## account, both wait until there is. Both run on the economy tick's
## zone_ticked, once a minute of game time per zone (HangarUpkeep).

const STARFURY := &"b5:aurora_starfury"
const MINUTE := 60.0
const PARTS := &"b5:machined_parts"

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)


## A Hyperion with one hangar for Starfuries holding [param stock] of them, and 100
## Machined Parts for repairs.
func _carrier(capacity := 4, stock := 0) -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	for node in carrier.find_children("*", "", true, false):
		if node is ShipStorage:
			node.get_parent().remove_child(node)
			node.free()
	carrier.ship_id = galaxy.ids.next_ship()
	var hangar := ShipStorage.new()
	hangar.name = &"Hangar"
	hangar.capacity = capacity
	hangar.accepts = [STARFURY]
	hangar.stock_id = STARFURY
	hangar.stock_count = stock
	carrier.add_child(hangar)
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	carrier.cargo.add(PARTS, 100)
	return carrier


func _hangar(carrier: Ship) -> ShipStorage:
	return carrier.get_component(ShipStorage) as ShipStorage


func _ledger() -> Ledger:
	return galaxy.state.economy.ledger


## [param carrier]'s operating fund, which pays for its ships.
func _fund(carrier: Ship) -> Account:
	return _ledger().account(Account.Owner.STATION, carrier.ship_id, Account.FUND_OPERATING)


func _pay_in(carrier: Ship, amount: int) -> void:
	assert_true(_ledger().mint(_fund(carrier), amount, "test"))


## A pilot launched from [param carrier]: the ship they fly, based there.
func _launch(carrier: Ship) -> Ship:
	var pilot := carrier.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "", "launched")
	var out := pilot.current_ship
	for ship in system.get_ships():
		if ship.is_spawning and not ship.is_queued_for_deletion():
			out = ship
	out.is_spawning = false
	return out


## [param minutes] economy minutes pass in the carrier's zone.
func _minutes(minutes: int) -> void:
	for i in minutes:
		galaxy.economy_tick.zone_ticked.emit(system, MINUTE)


func _price() -> int:
	return HangarUpkeep.replacement_price(STARFURY)


func test_a_lost_fighter_is_replaced_after_ten_minutes_and_paid_for_once() -> void:
	var carrier := _carrier(4, 1)
	_pay_in(carrier, 100_000)
	var fighter := _launch(carrier)
	assert_eq(_hangar(carrier).stored().size(), 0)
	fighter.destroy()
	assert_eq(_hangar(carrier).replacements().size(), 1, "one replacement on its way")
	_minutes(1)
	assert_eq(_fund(carrier).balance, 100_000 - _price(), "paid as it starts")
	_minutes(8)
	assert_eq(_hangar(carrier).stored().size(), 0, "not yet: 9 minutes")
	_minutes(1)
	assert_eq(_hangar(carrier).stored().size(), 1, "in at 10 minutes")
	assert_eq(_hangar(carrier).replacements().size(), 0)
	assert_eq(_fund(carrier).balance, 100_000 - _price(), "paid once")
	var record := _hangar(carrier).stored()[0]
	assert_eq(record.content_id, STARFURY)
	assert_eq(_hangar(carrier).ownership_of(record).home_id, carrier.ship_id, "based here")
	assert_eq(_hangar(carrier).ownership_of(record).owner_faction_id, ea.faction_id, "the base's side's")


func test_heavy_losses_are_made_good_one_at_a_time() -> void:
	var carrier := _carrier(4, 3)
	_pay_in(carrier, 100_000)
	var ships: Array[Ship] = [_launch(carrier), _launch(carrier), _launch(carrier)]
	for ship in ships:
		ship.destroy()
	assert_eq(_hangar(carrier).replacements().size(), 3)
	_minutes(10)
	assert_eq(_hangar(carrier).stored().size(), 1, "the first at 10 minutes")
	assert_eq(_fund(carrier).balance, 100_000 - 2 * _price(), "the second paid as it starts")
	_minutes(10)
	assert_eq(_hangar(carrier).stored().size(), 2, "the second at 20")
	_minutes(10)
	assert_eq(_hangar(carrier).stored().size(), 3, "the third at 30")
	assert_eq(_fund(carrier).balance, 100_000 - 3 * _price(), "each paid once")
	_minutes(10)
	assert_eq(_fund(carrier).balance, 100_000 - 3 * _price(), "nothing more")


func test_a_lost_ships_space_stays_kept_until_its_replacement_is_in() -> void:
	var carrier := _carrier(1, 1)
	_pay_in(carrier, 100_000)
	_launch(carrier).destroy()
	var visitor: Ship = Content.instantiate(STARFURY)
	visitor.ship_id = galaxy.ids.next_ship()
	system.add_ship(visitor)
	visitor.faction_id = aircrew.faction_id
	assert_false(_hangar(carrier).has_room_for(visitor), "kept for the replacement")
	_minutes(10)
	assert_eq(_hangar(carrier).spaces_used(), 1, "the replacement in its space")
	assert_false(_hangar(carrier).has_room_for(visitor))


func test_an_empty_fund_holds_a_replacement_until_money_is_paid_in() -> void:
	var carrier := _carrier(4, 1)
	_launch(carrier).destroy()
	_minutes(20)
	assert_eq(_hangar(carrier).stored().size(), 0, "nothing to pay with: it waits")
	assert_eq(_hangar(carrier).replacements().size(), 1, "still wanted")
	_pay_in(carrier, _price() - 1)
	_minutes(5)
	assert_eq(_fund(carrier).balance, _price() - 1, "not enough: nothing taken")
	_pay_in(carrier, 1)
	_minutes(10)
	assert_eq(_hangar(carrier).stored().size(), 1, "10 minutes after it was paid for")
	assert_eq(_fund(carrier).balance, 0)


func test_a_visitors_loss_is_not_replaced_and_frees_its_space() -> void:
	var carrier := _carrier(1, 0)
	_pay_in(carrier, 100_000)
	var visitor: Ship = Content.instantiate(STARFURY)
	visitor.ship_id = galaxy.ids.next_ship()
	system.add_ship(visitor)
	visitor.faction_id = aircrew.faction_id
	visitor.ownership = ShipOwnership.for_faction(aircrew.faction_id, 999)  # Based elsewhere.
	_hangar(carrier).launched(visitor)
	visitor.destroy()
	assert_eq(_hangar(carrier).replacements().size(), 0, "not this base's ship")
	assert_eq(_hangar(carrier).spaces_used(), 0, "its space is free")


func test_a_ship_that_docks_home_is_not_replaced() -> void:
	var carrier := _carrier(4, 1)
	_pay_in(carrier, 100_000)
	var fighter := _launch(carrier)
	assert_true(DockingPolicy.bring_aboard(carrier, fighter))
	_minutes(10)
	assert_eq(_hangar(carrier).replacements().size(), 0)
	assert_eq(_hangar(carrier).stored().size(), 1, "only itself")
	assert_eq(_fund(carrier).balance, 100_000)


func test_an_empty_hangar_launches_nothing_now_that_replacements_exist() -> void:
	var carrier := _carrier(1, 0)
	var pilot := carrier.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_ne(ShipLaunch.launch(carrier, pilot, galaxy.ids), "", "no free new fighter")
	assert_eq(ShipLaunch.choices_for(carrier, pilot, galaxy.ids), [] as Array[Dictionary], "nothing to pick")


func test_a_respawned_pilot_takes_a_stored_ship_and_the_base_pays_the_replacement() -> void:
	var carrier := _carrier(4, 2)
	_pay_in(carrier, 100_000)
	var fighter := _launch(carrier)
	fighter.destroy()  # Its pilot respawns aboard: military respawns are free.
	var again := _launch(carrier)
	assert_not_null(again, "a stored ship")
	assert_eq(_hangar(carrier).stored().size(), 0)
	_minutes(10)
	assert_eq(_hangar(carrier).stored().size(), 1, "the lost one replaced")
	assert_eq(_fund(carrier).balance, 100_000 - _price())


## A stored Starfury of [param carrier] with its hull at [param hull] of 200 and
## its first system at [param system] points.
func _damaged(carrier: Ship, hull: int, system_points: float) -> ObjectRecord:
	var fighter := _launch(carrier)
	fighter.health = hull
	fighter.system_healths[0].points = system_points
	assert_true(DockingPolicy.bring_aboard(carrier, fighter))
	return _hangar(carrier).stored()[-1]


func _full_points() -> PackedFloat32Array:
	var fighter: Ship = autofree(Content.instantiate(STARFURY))
	SystemHealth.equip(fighter)
	var out := PackedFloat32Array()
	for h in SystemHealth.all_of(fighter):
		out.append(h.max_points)
	return out


func test_a_damaged_stored_ship_is_repaired_over_time_and_paid_for() -> void:
	var carrier := _carrier(4, 1)
	_pay_in(carrier, 100_000)
	var record := _damaged(carrier, 40, 5.0)
	_minutes(1)
	assert_gt(record.health.hull, 40, "mending")
	assert_lt(record.health.hull, 200, "not at once")
	var after_one := _fund(carrier).balance
	assert_lt(after_one, 100_000, "paid for")
	_minutes(20)
	assert_eq(record.health.hull, 200, "full hull")
	assert_eq(record.health.system_points, _full_points(), "every system at full points")
	var spent := 100_000 - _fund(carrier).balance
	assert_gt(spent, 0)
	assert_lt(spent, _price(), "cheaper than a new one")
	_minutes(5)
	assert_eq(_fund(carrier).balance, 100_000 - spent, "nothing more once whole")


func test_repairs_wait_for_money() -> void:
	var carrier := _carrier(4, 1)
	var record := _damaged(carrier, 40, 5.0)
	_minutes(5)
	assert_eq(record.health.hull, 40, "nothing to pay with")
	_pay_in(carrier, 100_000)
	_minutes(1)
	assert_gt(record.health.hull, 40, "mending once paid in")


func test_a_wrecked_starfury_takes_ten_parts_from_its_carriers_hold() -> void:
	# Owner, 2026-12-25: stations and capital ships use Machined Parts to repair ships.
	var carrier := _carrier(4, 1)
	_pay_in(carrier, 100_000)
	var record := _damaged(carrier, 1, 0.0)
	for i in record.health.system_points.size():
		var points := record.health.system_points
		points[i] = 0.0
		record.health.system_points = points
	_minutes(20)
	assert_eq(record.health.hull, 200, "whole")
	assert_eq(carrier.cargo.units(PARTS), 90, "10 parts, however many minutes it took")
	_minutes(5)
	assert_eq(carrier.cargo.units(PARTS), 90, "nothing more once whole")


func test_repairs_wait_for_parts_and_cost_nothing_meanwhile() -> void:
	var carrier := _carrier(4, 1)
	_pay_in(carrier, 100_000)
	carrier.cargo.remove(PARTS, 100)
	var record := _damaged(carrier, 40, 5.0)
	_minutes(5)
	assert_eq(record.health.hull, 40, "nothing to mend it with")
	assert_eq(_fund(carrier).balance, 100_000, "nor charged for it")
	carrier.cargo.add(PARTS, 10)
	_minutes(1)
	assert_gt(record.health.hull, 40, "mending once some are aboard")


func test_repairs_that_cant_be_paid_use_no_parts() -> void:
	var carrier := _carrier(4, 1)
	_damaged(carrier, 40, 5.0)
	_minutes(5)
	assert_eq(carrier.cargo.units(PARTS), 100)


func test_stations_and_carriers_start_with_parts_and_want_more() -> void:
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(world)
	world.scenario_id = &"b5:sandbox"
	assert_true(world.start_new_world())
	var seen := 0
	for zone in world.zones.systems():
		for object: SpaceObject in zone.get_objects():
			if object is Ship and ShipStorage.all_of(object).size() > 0:
				seen += 1
				assert_gt(object.cargo.target(PARTS), 0, "%s wants them" % object.name)
				assert_gt(object.cargo.units(PARTS), 0, "%s has some" % object.name)
	assert_gte(seen, 8, "Babylon 5, five trade stations, the Hyperion and the Raider carrier")


func test_a_station_saved_before_parts_existed_gets_some() -> void:
	# Babylon 5's scenario sets a target, but its stock is not given to a saved hold.
	var station := _carrier()
	station.cargo.remove(PARTS, 100)
	station.cargo.set_target(PARTS, 1000)
	station.cargo.restore({&"b5:water": 10} as Dictionary[StringName, int])
	RepairParts.provision(station)
	assert_eq(station.cargo.units(PARTS), RepairParts.WANTED)
	assert_eq(station.cargo.target(PARTS), 1000, "the scenario's")


func test_a_station_saved_with_no_parts_left_gets_none() -> void:
	var station := _carrier()
	station.cargo.restore({PARTS: 0} as Dictionary[StringName, int])
	RepairParts.provision(station)
	assert_eq(station.cargo.units(PARTS), 0)


func test_a_private_ship_is_repaired_at_its_owners_cost() -> void:
	var carrier := _carrier(4, 1)
	var record := _damaged(carrier, 40, 5.0)
	var owner_pilot := 4242
	record.ownership = ShipOwnership.for_pilot(owner_pilot)
	var wallet := _ledger().account(Account.Owner.CHARACTER, owner_pilot)
	_pay_in(carrier, 100_000)
	_minutes(3)
	assert_eq(record.health.hull, 40, "the base doesn't pay for it")
	assert_eq(_fund(carrier).balance, 100_000)
	assert_true(_ledger().mint(wallet, 10_000, "test"))
	_minutes(1)
	assert_gt(record.health.hull, 40, "its owner pays")
	assert_lt(wallet.balance, 10_000)


func test_a_players_ship_is_repaired_from_the_players_wallet_whoever_they_are_now() -> void:
	var carrier := _carrier(4, 1)
	var record := _damaged(carrier, 40, 5.0)
	record.ownership = ShipOwnership.new()
	record.ownership.owner_player_id = 7  # Away, or between lives: no character now.
	var wallet := _ledger().account(Account.Owner.PLAYER, 7)
	assert_true(_ledger().mint(wallet, 10_000, "test"))
	_minutes(1)
	assert_gt(record.health.hull, 40, "the player's wallet pays")
	assert_lt(wallet.balance, 10_000)


# Arena modes (PvE, PvP; owner 2026-12-21: "instant and infinite respawns"):
# RespawnRules.unlimited_craft. A pilot launches at once every time: no
# queue, no wait, no charge, no hangar limit.

func _arena() -> void:
	galaxy.spawns.rules = RespawnRules.new()
	galaxy.spawns.rules.unlimited_craft = true


func test_an_arena_hangar_launches_at_once_every_time() -> void:
	_arena()
	var carrier := _carrier(1, 1)
	var first := _launch(carrier)
	assert_not_null(first, "its stored ship")
	for i in 2:  # The Hyperion's other two bays (a fourth at once would wait for a bay, as anywhere).
		assert_not_null(_launch(carrier), "a new one past the hangar's room, at once")
	assert_eq(_hangar(carrier).replacements().size(), 0)


func test_an_arena_loss_is_not_queued_or_charged() -> void:
	_arena()
	var carrier := _carrier(4, 1)
	_pay_in(carrier, 100_000)
	_launch(carrier).destroy()
	assert_eq(_hangar(carrier).replacements().size(), 0, "no replacement to wait for")
	var record := _damaged(carrier, 40, 5.0)
	assert_null(record.health, "an arena mends a docked ship at once")
	_minutes(15)
	assert_eq(_fund(carrier).balance, 100_000, "nothing charged")
	assert_not_null(_launch(carrier), "and the next launch goes at once")


func test_an_arena_pilot_whose_fighter_started_flying_relaunches_at_once() -> void:
	# A scenario's fighter, never launched from a hangar: its pilot respawns
	# aboard and launches again, though the hangar is empty and it was never based.
	_arena()
	var carrier := _carrier(1, 0)
	var fighter: Ship = Content.instantiate(STARFURY)
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = aircrew.faction_id
	var pilot_id := galaxy.ids.next_pilot()
	fighter.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, pilot_id))
	fighter.place(Transform3D(Basis(), Vector3(0, 0, 3000)))
	fighter.destroy()
	var back: Character = null
	for c in carrier.get_crew():
		if c.pilot_id == pilot_id and not c.is_queued_for_deletion():
			back = c
	assert_not_null(back, "respawned aboard at once")
	if back == null:
		return
	assert_eq(ShipLaunch.launch(carrier, back, galaxy.ids), "", "launches at once")


func test_pve_and_pvp_are_arenas_and_the_sandbox_is_not() -> void:
	for id: StringName in [&"b5:pve", &"b5:pvp"]:
		var scenario := load(Content.path_of(id)) as Scenario
		assert_true(scenario.respawn != null and scenario.respawn.unlimited_craft, "%s: unlimited craft" % id)
		for entry in scenario.ships:
			assert_eq(entry.operating_funds, 0, "%s: no fund to keep" % id)
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var scenario := load(Content.path_of(id)) as Scenario
		assert_false(scenario.respawn != null and scenario.respawn.unlimited_craft, "%s: hangars count" % id)


func test_an_arena_ship_docks_and_is_whole_again() -> void:
	_arena()
	var carrier := _carrier(4, 1)
	var fighter := _launch(carrier)
	var id := fighter.ship_id
	fighter.health = 40
	assert_true(DockingPolicy.bring_aboard(carrier, fighter))
	await wait_physics_frames(1)
	var again := _launch(carrier)
	assert_eq(again.ship_id, id, "the same ship")
	assert_eq(again.health, again.max_health, "mended at once")
