extends GutTest
## What a player's own client is told of their money and cargo (economy slice
## 3, #31): their wallet, what they may spend for their faction, and the hold of
## the ship they are aboard. Theirs alone, and sent only when it changes.

const PEER := 42

var galaxy: Galaxy
var ea: Faction
var ship: Ship
var hold: CargoHold


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	hold = CargoHold.new()
	hold.capacity_m3 = 30.0
	ship.add_child(hold)
	system.add_ship(ship)
	ship.faction_id = ea.faction_id


func _player(player_name: String, peer: int) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", peer)
	return ship.get_node("CrewMultiplayerSpawner").spawn(Character.pilot_data(player_name, ea.faction_id,
			peer, galaxy.ids.next_pilot(), players.find_player_by_netid(peer).player_id))


func test_it_tells_a_player_their_money_and_cargo() -> void:
	var me := _player("Trader", PEER)
	var economy := galaxy.state.economy
	economy.ledger.mint(economy.wallet_of(me), 700, "test")
	hold.add(&"b5:water", 4)
	var told := galaxy.purse.purse_of(me)
	assert_eq(told.money, 700)
	assert_eq(told.budget, -1, "may not spend the faction's")
	assert_eq(told.cargo, {&"b5:water": 4})
	assert_eq(told.capacity, 30.0)
	economy.ledger.mint(economy.treasury(ea), 5000, "test")
	economy.set_spending_rules(ea, 0, 100, 50)
	assert_eq(galaxy.purse.purse_of(me).budget, 50, "not the treasury's balance: only what they may spend")


func test_it_is_sent_only_when_it_changes() -> void:
	var me := _player("Trader", PEER)
	assert_true(galaxy.purse.changed_for(PEER, me), "the first time")
	assert_false(galaxy.purse.changed_for(PEER, me))
	hold.add(&"b5:water", 1)
	assert_true(galaxy.purse.changed_for(PEER, me))
	assert_false(galaxy.purse.changed_for(PEER, me))
	var other := _player("Other", 43)
	assert_true(galaxy.purse.changed_for(43, other), "each player on their own")


func test_someone_back_after_leaving_is_told_again() -> void:
	var me := _player("Trader", PEER)
	galaxy.purse.changed_for(PEER, me)
	galaxy.purse.forget_peer(PEER)
	assert_true(galaxy.purse.changed_for(PEER, me))


func test_aboard_a_station_there_is_no_cargo_of_ones_own() -> void:
	ship.is_station = true
	assert_eq(galaxy.purse.purse_of(_player("Trader", PEER)).capacity, 0.0)


func test_the_host_is_told_without_the_network() -> void:
	var me := _player("Host", multiplayer.get_unique_id())
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(me), 9, "test")
	galaxy.purse.update()
	assert_eq(galaxy.purse.money, 9)


func test_a_new_world_forgets_the_old_ones_money() -> void:
	galaxy.purse.receive({"money": 9, "budget": 3, "cargo": {&"b5:water": 1}, "capacity": 5.0})
	assert_true(galaxy.purse.known)
	galaxy.purse.forget_world()
	assert_false(galaxy.purse.known)
	assert_eq(galaxy.purse.cargo, {})
