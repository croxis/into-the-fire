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


func test_who_starts_aboard_is_based_at_io_and_flies_its_patrols() -> void:
	# Owner, 2026-12-27: players fly their home station's patrols, and the freighter has no wings.
	var pilot := _pilot()
	assert_eq(pilot.wing_carrier_id, station.ship_id, "in Io's air group")
	assert_ne(pilot.wing, "")
	var patrol := CommanderPatrol.keep_player_patrol_posted(galaxy.state.objectives, station, 20000.0)
	assert_eq(galaxy.state.objectives.claim(patrol.id, pilot.pilot_id, pilot.faction, galaxy.factions,
			pilot.wing_carrier_id, true), "")


func test_its_home_is_kept_when_its_world_continues() -> void:
	assert_eq(WorldSpawner.record_of(ship, Content.registry).ownership.home_id, station.ship_id)


func test_a_home_that_isnt_in_the_scenario_is_an_error() -> void:
	var scenario: Scenario = load(Content.registry.path_of(&"b5:testbox")).duplicate()
	var freighter: ScenarioShip = scenario.ships.filter(func(s: ScenarioShip) -> bool: return s.ship_name == NAME)[0].duplicate()
	freighter.home = "Nowhere"
	scenario.ships = scenario.ships + ([freighter] as Array[ScenarioShip])
	assert_true("\n".join(ScenarioLoader.validate(scenario, Content.registry)).contains("home 'Nowhere'"))


func test_docked_it_stays_by_the_station() -> void:
	var before := ship.global_position - station.global_position
	await Ticks.run(1200, NetworkTime.tick, 10)
	assert_almost_eq(ship.global_position - station.global_position, before, Vector3.ONE * 0.5)


func test_a_player_buys_sells_back_leaves_and_docks_again() -> void:
	var pilot := _pilot()
	var market := station.get_component(Market) as Market
	var wallet: Account = galaxy.state.economy.wallet_of(pilot)
	var start := galaxy.spawns.starting_money  # The scenario's.
	assert_eq(wallet.balance, start, "no fee: it starts docked")
	var stock := market.stock(&"b5:water")
	var supplies := ship.cargo.units(&"b5:water")  # Its crew's (LifeSupport).
	var cost: int = market.quote_buy(&"b5:water", 10)
	assert_eq(market.trade(pilot, &"b5:water", 10, false, cost, false), "")
	assert_eq(ship.cargo.units(&"b5:water"), supplies + 10)
	assert_eq(market.stock(&"b5:water"), stock - 10)
	assert_eq(wallet.balance, start - cost)
	var pays: int = market.quote_sell(&"b5:water", 10)
	assert_eq(market.trade(pilot, &"b5:water", 10, true, pays, false), "")
	assert_eq(ship.cargo.units(&"b5:water"), supplies)
	assert_eq(wallet.balance, start, "sold back for what it cost")

	assert_eq(ship.docking.depart(), "")
	await Ticks.run(1000, NetworkTime.tick, 10)
	assert_false(ship.is_docked(), "backed out")
	assert_ne(market.trade(pilot, &"b5:water", 1, false, 1000000, false), "", "no trade away from the dock")

	_line_up(station.get_node("CapitalDock"), 30.0)
	station.deck.request_dock(ship)
	await Ticks.run(60, NetworkTime.tick + 1000)
	assert_true(CapitalDocking.joined(ship, station), "docked again")
	assert_eq(wallet.balance, start - market.docking_fee, "the docking fee")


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


## Metres out of a dock at [param at] where the freighter, flown straight in,
## would touch the hull of [param of].
func _hits(of: Ship, at: Transform3D) -> Array[int]:
	var port := ship.global_transform.orthonormalized().affine_inverse() * ship.docking.global_position
	var facing := Basis(at.basis.y, PI) * at.basis
	var out: Array[int] = []
	for off in range(0, 501, 20):
		var where := Transform3D(facing, at * Vector3(0, 0, -off) - facing * port)
		for part: CollisionShape3D in ship.find_children("CollisionShape3D*", "CollisionShape3D", false):
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = part.shape
			query.transform = where * part.transform
			query.exclude = [ship.get_rid()]
			var touched := of.get_world_3d().direct_space_state.intersect_shape(query)
			if touched.any(func(hit: Dictionary) -> bool: return hit.collider == of or of.is_ancestor_of(hit.collider)):
				out.append(off)
				break
	return out


func test_it_fits_every_dock_it_trades_at() -> void:
	await Ticks.run(2, NetworkTime.tick)
	var b5: Ship = galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5")
	for at: Ship in [station, b5]:
		var docks := DockingPolicy.capital_docks_of(at)
		assert_gt(docks.size(), 0)
		for dock in docks:
			assert_eq(_hits(at, dock.global_transform.orthonormalized()), [] as Array[int], "%s %s" % [at.name, dock.name])
	# Between Babylon 5's arms, where its dock was until 2026-12-21, it doesn't fit.
	var between := (b5.get_node("CapitalDock") as Node3D).global_transform.orthonormalized()
	assert_gt(_hits(b5, between * Transform3D(Basis(), Vector3(0, 0, 371.5))).size(), 0)
