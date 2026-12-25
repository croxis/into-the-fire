extends GutTest
## Pay for guarding a cargo ship (#76; owner 2026-12-24): a player flying a small craft
## within 5 km of an NPC shuttle of their side on a cargo run gets 50 cr a whole minute,
## 20 minutes a trip at most, from their top faction's treasury when it docks. Destroyed
## first: nothing.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const STARFURY := &"b5:aurora_starfury"
const MINUTE := 3600  # Ticks.

var galaxy: Galaxy
var system: System
var ea: Faction
var colonies: Faction
var station: Ship
var shuttle: Ship
var run: Objective
var ann: Character
var pay: EscortPay
var _tick := 0


func before_each() -> void:
	_tick = 0
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	colonies = galaxy.factions.create("Jovian Colonies", true)
	colonies.parent_faction = ea
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	galaxy.state.economy.ledger.open_with(Account.Owner.FACTION, ea.faction_id, 100_000)
	station = Content.instantiate(&"b5:ea_trade_station")
	station.ship_id = galaxy.ids.next_ship()
	station.name = "Io"
	system.add_station(station)
	station.faction_id = colonies.faction_id
	shuttle = _ship(SHUTTLE, colonies, Vector3(0, 0, 50_000))
	var npc := shuttle.spawn_crew(Character.pilot_data("Ens Fischer", colonies.faction_id, 0, galaxy.ids.next_pilot()))
	run = _run_for(shuttle, npc)
	ann = _player("Ann", ea, Vector3(1000, 0, 50_000))
	pay = galaxy.escort_pay


func _run_for(ship: Ship, npc: Character) -> Objective:
	return galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, 0, npc.pilot_id, colonies.faction_id, {
		"anchor_ship_id": station.ship_id, "system": "Here", "craft_id": ship.ship_id,
		"from_id": station.ship_id, "from_system": "Here", "to_id": station.ship_id, "to_system": "Here",
		"good": &"b5:water", "units": 1, "step": CargoRun.Step.HOME, "sold": 0, "spent": 0, "earned": 0}, "Carry")


func _ship(content_id: StringName, side: Faction, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(content_id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = side.faction_id
	ship.place(Transform3D(Basis(), at))
	return ship


func _player(who: String, side: Faction, at: Vector3, content_id := STARFURY) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(who, "pw", multiplayer.get_unique_id())
	var ship := _ship(content_id, side, at)
	var c: Character = ship.spawn_crew(Character.pilot_data(who, side.faction_id,
			multiplayer.get_unique_id(), galaxy.ids.next_pilot(), (players.get_node(who) as Player).player_id, 0))
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


func _wait(minutes: float) -> void:
	for i in roundi(minutes * MINUTE / EscortPay.CHECK_TICKS):
		_tick += EscortPay.CHECK_TICKS
		pay.check()


func _wallet(who: Character) -> int:
	return galaxy.state.economy.wallet_of(who).balance


func test_whole_minutes_beside_it_are_paid_when_it_docks() -> void:
	_wait(3.5)
	assert_eq(_wallet(ann), 0, "not before")
	assert_true(DockingPolicy.bring_aboard(station, shuttle))
	assert_eq(_wallet(ann), 150)
	assert_eq(galaxy.state.economy.treasury(ea).balance, 99_850)
	assert_string_contains(ann.current_ship.comms_reply, "150 cr")
	assert_string_contains(ann.current_ship.comms_reply, "3 min")


func test_the_player_hears_that_it_counts() -> void:
	_wait(0.5)
	assert_eq(ann.current_ship.comms_reply, "")
	_wait(0.5)
	assert_string_contains(ann.current_ship.comms_reply, "once it docks")


func test_time_away_from_it_does_not_count() -> void:
	_wait(1)
	ann.current_ship.place(Transform3D(Basis(), Vector3(5100, 0, 50_000)))
	_wait(5)
	ann.current_ship.place(Transform3D(Basis(), Vector3(4900, 0, 50_000)))
	_wait(1)
	DockingPolicy.bring_aboard(station, shuttle)
	assert_eq(_wallet(ann), 100)


func test_twenty_minutes_a_trip_at_most() -> void:
	_wait(25)
	DockingPolicy.bring_aboard(station, shuttle)
	assert_eq(_wallet(ann), 1000)


func test_each_trip_is_paid_once() -> void:
	_wait(2)
	DockingPolicy.bring_aboard(station, shuttle)
	pay.docked(shuttle)
	assert_eq(_wallet(ann), 100)


func test_a_shuttle_destroyed_pays_nothing() -> void:
	_wait(5)
	shuttle.destroy()
	assert_eq(_wallet(ann), 0)
	assert_string_contains(ann.current_ship.comms_reply, "no pay")
	pay.docked(shuttle)
	assert_eq(_wallet(ann), 0)


func test_two_guards_are_each_paid_in_full() -> void:
	var bob := _player("Bob", colonies, Vector3(-1000, 0, 50_000))
	_wait(2)
	DockingPolicy.bring_aboard(station, shuttle)
	assert_eq(_wallet(ann), 100)
	assert_eq(_wallet(bob), 100)


func test_two_shuttles_at_once_are_not_paid_twice() -> void:
	var second := _ship(SHUTTLE, colonies, Vector3(3000, 0, 50_000))
	_run_for(second, second.spawn_crew(
			Character.pilot_data("Ens Two", colonies.faction_id, 0, galaxy.ids.next_pilot())))
	_wait(4)
	DockingPolicy.bring_aboard(station, shuttle)
	DockingPolicy.bring_aboard(station, second)
	assert_eq(_wallet(ann), 200, "a minute counts for the nearest one")


func test_only_a_small_craft_of_its_side_with_a_player_at_the_helm() -> void:
	var raiders := galaxy.factions.create("Raiders", true)
	raiders.relations[ea.faction_id] = -10
	var spy := _player("Rae", raiders, Vector3(0, 1000, 50_000), SHUTTLE)
	spy.current_ship.transponder.cover_faction_id = ea.faction_id
	var captain := _player("Cap", ea, Vector3(0, -3000, 50_000), &"b5:hyperion")
	var away := _player("Afk", ea, Vector3(0, 2000, 50_000))
	away.player_connected = false
	_wait(2)
	DockingPolicy.bring_aboard(station, shuttle)
	assert_eq(_wallet(spy), 0, "a Raider under cover is not of its side")
	assert_eq(_wallet(captain), 0)
	assert_eq(_wallet(away), 0)
	assert_eq(_wallet(ann), 100)


func test_a_ship_with_no_cargo_run_pays_nothing() -> void:
	galaxy.state.objectives.cancel(run.id)
	_wait(5)
	DockingPolicy.bring_aboard(station, shuttle)
	assert_eq(_wallet(ann), 0)


func test_minutes_go_on_through_a_jump() -> void:
	_wait(1)
	var there: System = preload("res://systems/system_template.tscn").instantiate()
	there.name = "There"
	galaxy.zones.add_system(there)
	shuttle = ZoneTransfer.move(shuttle, there, Transform3D(), Vector3.ZERO, Vector3.ZERO)
	var id := ann.get_player_id()
	ZoneTransfer.move(ann.current_ship, there, Transform3D(Basis(), Vector3(500, 0, 0)), Vector3.ZERO, Vector3.ZERO)
	ann = null
	_wait(1)
	pay.docked(shuttle)
	assert_eq(galaxy.state.economy.ledger.account(Account.Owner.PLAYER, id).balance, 100)


func test_a_treasury_too_short_pays_nothing_and_says_so() -> void:
	var ledger := galaxy.state.economy.ledger
	ledger.sink(galaxy.state.economy.treasury(ea), 99_950, "test")
	_wait(2)
	DockingPolicy.bring_aboard(station, shuttle)
	assert_eq(_wallet(ann), 0)
	assert_string_contains(ann.current_ship.comms_reply, "can't pay")


func test_a_new_world_forgets_it() -> void:
	_wait(5)
	pay.forget_world()
	pay.docked(shuttle)
	assert_eq(_wallet(ann), 0)
