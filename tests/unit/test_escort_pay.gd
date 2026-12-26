extends GutTest
## Pay for guarding a cargo ship (#76; owner 2026-12-24): a player flying a small craft
## within 5 km of an NPC shuttle of their side on a cargo run gets 50 cr a whole minute,
## 20 minutes a trip at most, from their top faction's treasury when it docks. Destroyed
## first: nothing.

const Build := preload("res://tests/unit/build.gd")
const SHUTTLE := &"b5:ea_shuttle_cargo"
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
	galaxy = Build.galaxy(self)
	ea = galaxy.factions.create("Earth Alliance", true)
	colonies = galaxy.factions.create("Jovian Colonies", true)
	colonies.parent_faction = ea
	system = Build.system(galaxy, "Here")
	galaxy.state.economy.ledger.open_with(Account.Owner.FACTION, ea.faction_id, 100_000)
	station = Build.station(galaxy, system, "Io", colonies)
	shuttle = Build.ship(galaxy, system, SHUTTLE, colonies, Vector3(0, 0, 50_000))
	var npc := Build.npc(galaxy, shuttle, "Ens Fischer")
	run = _run_for(shuttle, npc)
	ann = Build.player(galaxy, Build.starfury(galaxy, system, ea, Vector3(1000, 0, 50_000)), "Ann")
	pay = galaxy.escort_pay


func _run_for(ship: Ship, npc: Character) -> Objective:
	return galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, 0, npc.pilot_id, colonies.faction_id, {
		"anchor_ship_id": station.ship_id, "system": "Here", "craft_id": ship.ship_id,
		"from_id": station.ship_id, "from_system": "Here", "to_id": station.ship_id, "to_system": "Here",
		"good": &"b5:water", "units": 1, "step": CargoRun.Step.HOME, "sold": 0, "spent": 0, "earned": 0}, "Carry")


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
	var bob := Build.player(galaxy, Build.starfury(galaxy, system, colonies, Vector3(-1000, 0, 50_000)), "Bob")
	_wait(2)
	DockingPolicy.bring_aboard(station, shuttle)
	assert_eq(_wallet(ann), 100)
	assert_eq(_wallet(bob), 100)


func test_two_shuttles_at_once_are_not_paid_twice() -> void:
	var second := Build.ship(galaxy, system, SHUTTLE, colonies, Vector3(3000, 0, 50_000))
	_run_for(second, Build.npc(galaxy, second, "Ens Two"))
	_wait(4)
	DockingPolicy.bring_aboard(station, shuttle)
	DockingPolicy.bring_aboard(station, second)
	assert_eq(_wallet(ann), 200, "a minute counts for the nearest one")


func test_only_a_small_craft_of_its_side_with_a_player_at_the_helm() -> void:
	var raiders := galaxy.factions.create("Raiders", true)
	raiders.relations[ea.faction_id] = -10
	var spy := Build.player(galaxy, Build.ship(galaxy, system, SHUTTLE, raiders, Vector3(0, 1000, 50_000)), "Rae")
	spy.current_ship.transponder.cover_faction_id = ea.faction_id
	var captain := Build.player(galaxy, Build.ship(galaxy, system, &"b5:hyperion", ea, Vector3(0, -3000, 50_000)), "Cap")
	var away := Build.player(galaxy, Build.starfury(galaxy, system, ea, Vector3(0, 2000, 50_000)), "Afk")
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
