extends GutTest
## The starter freighter (economy slice 3, #31): the Testbox and the Sandbox
## start one docked at Io's trade station; a player starts aboard it, buys,
## sells back, leaves and docks again.

const Ticks := preload("res://tests/unit/ticks.gd")
const NAME := "EAS Tradewind"

var galaxy: Galaxy
var sol: System
var station: Ship
var ship: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	_build(&"b5:testbox")


func _build(scenario_id: StringName) -> void:
	galaxy.scenario_id = scenario_id
	assert_true(galaxy.start_new_world())
	_find()


func _find() -> void:
	sol = galaxy.zones.system_for_content(&"b5:sol_system")
	station = sol.get_node_or_null("ships/Io Trade Station")
	ship = sol.get_node_or_null("ships/" + NAME)


func after_each() -> void:
	NetworkTime._tick = 0  # Continuing a world moves the game's clock.


## Player 7 starts aboard, as SpawnService puts them, and takes the helm.
func _pilot() -> Character:
	var pilot := galaxy.spawns.enter_world(ship, "Trader", station.faction, 1, 7)
	assert_not_null(pilot, "room aboard")
	assert_eq((ship.get_node("Consoles/Helm") as Console).take(pilot), "", "at the helm")
	return pilot


## Its port [param off] m out of [param dock], nose in, moving with the station.
func _line_up(dock: CapitalDock, off: float) -> void:
	var at := dock.global_basis.orthonormalized()
	var facing := Basis(at.y, PI) * at
	var port := ship.global_transform.affine_inverse() * ship.docking.global_position
	ship.place(Transform3D(facing, dock.global_position + dock.out() * off - facing * port))
	ship.linear_velocity = station.motion_velocity()


func test_both_open_scenarios_start_one_docked() -> void:
	for id: StringName in [&"b5:testbox", &"b5:sandbox"]:
		if id != &"b5:testbox":
			remove_child(galaxy)
			galaxy.free()
			galaxy = preload("res://Galaxy.tscn").instantiate()
			add_child_autofree(galaxy)
			_build(id)
		assert_not_null(ship, id)
		if ship == null:
			return
		assert_true(ship.cargo.exists())
		assert_true(CapitalDocking.joined(ship, station), "%s: docked" % id)


func test_a_player_of_the_stations_side_may_start_aboard() -> void:
	var points: Dictionary = galaxy.spawns.spawn_points(station.faction)
	assert_has(points[String(sol.name)], NAME)
	assert_ne(points[String(sol.name)][0], NAME, "the station is still the first choice")


func test_docked_it_stays_by_the_station() -> void:
	var before := ship.global_position - station.global_position
	await Ticks.run(1200, NetworkTime.tick, 10)
	assert_almost_eq(ship.global_position - station.global_position, before, Vector3.ONE * 0.5)


func test_a_player_buys_sells_back_leaves_and_docks_again() -> void:
	var pilot := _pilot()
	var market := station.get_component(Market) as Market
	var wallet: Account = galaxy.state.economy.wallet_of(pilot)
	assert_eq(wallet.balance, 1000, "no fee: it starts docked")
	var stock := market.stock(&"b5:water")
	var cost: int = market.quote_buy(&"b5:water", 10)
	assert_eq(market.trade(pilot, &"b5:water", 10, false, cost, false), "")
	assert_eq(ship.cargo.units(&"b5:water"), 10)
	assert_eq(market.stock(&"b5:water"), stock - 10)
	assert_eq(wallet.balance, 1000 - cost)
	var pays: int = market.quote_sell(&"b5:water", 10)
	assert_eq(market.trade(pilot, &"b5:water", 10, true, pays, false), "")
	assert_eq(ship.cargo.units(&"b5:water"), 0)
	assert_eq(wallet.balance, 1000, "sold back for what it cost")

	assert_eq(ship.docking.depart(), "")
	await Ticks.run(1000, NetworkTime.tick, 10)
	assert_false(ship.is_docked(), "backed out")
	assert_ne(market.trade(pilot, &"b5:water", 1, false, 1000000, false), "", "no trade away from the dock")

	_line_up(station.get_node("CapitalDock"), 30.0)
	station.deck.request_dock(ship)
	await Ticks.run(60, NetworkTime.tick + 1000)
	assert_true(CapitalDocking.joined(ship, station), "docked again")
	assert_eq(wallet.balance, 1000 - market.docking_fee, "the docking fee")


func test_it_is_still_docked_when_its_world_continues() -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	await Ticks.run(60, 0)
	assert_eq(WorldSave.save(galaxy, store, 60), OK)
	remove_child(galaxy)
	galaxy.free()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	store.close()
	_find()
	assert_true(ship != null and CapitalDocking.joined(ship, station), "docked")


func test_a_dock_holds_one_ship() -> void:
	var other: Ship = Content.instantiate(&"b5:ea_freighter_medium")
	other.ship_id = galaxy.ids.next_ship()
	sol.add_ship(other)
	other.faction_id = station.faction_id
	other.global_transform = ship.global_transform
	DockingPolicy.hold_at_docks([station, ship, other] as Array[SpaceObject], 0)
	assert_true(ship.is_docked())
	assert_false(other.is_docked(), "taken already")


func test_the_shot_down_dont_respawn_aboard_it() -> void:
	# It launches no fighters, so they would be stuck there.
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	sol.add_ship(fighter)
	fighter.global_position = ship.global_position + Vector3(0, 300, 0)
	assert_eq(sol.nearest_carrier_on_side(station.faction, fighter), station)
