extends GutTest
## Escorts, step 5 (#71; owner, 2026-12-23): a player asks a station or carrier of
## their side for an escort by comms (EscortRequest). Its commander grants it when
## fighters are free. The server decides who asks, and for which ship.

const FIGHTER := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"

var galaxy: Galaxy
var system: System
var ea: Faction
var narn: Faction
var home: Ship
var other: Ship
var ship: Ship
var me: Character
var _saved_tick: int


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 100
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.escort_fighters = 2
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	home = _station("Home", Vector3.ZERO)
	other = _station("Other", Vector3(0, 0, -30_000))
	for i in 5:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = FIGHTER
		(home.get_component(ShipStorage) as ShipStorage).stored().append(r)
	_command(home, 0)
	ship = _shuttle(ea, Vector3(0, 0, -8000))
	me = _player_flies(ship)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _station(title: String, at: Vector3) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	return s


func _shuttle(side: Faction, at: Vector3) -> Ship:
	var s: Ship = Content.instantiate(SHUTTLE)
	s.ship_id = galaxy.ids.next_ship()
	s.faction_id = side.faction_id
	system.add_ship(s)
	s.place(Transform3D(Basis(), at))
	return s


func _sit(who: Character, where: Ship, capability: Script) -> void:
	for console: Console in where.find_children("*", "Console", true, false):
		if console.get_capability(capability):
			console.occupy(who)
			return
	fail_test("no such console")


## Somebody commands [param station]: an NPC, or player [param player_id].
func _command(station: Ship, player_id: int) -> Character:
	var c := station.spawn_crew(Character.pilot_data("Cmdr", ea.faction_id, 1, galaxy.ids.next_pilot(), player_id))
	_sit(c, station, CommandCapability)
	return c


## This machine's player at the helm of [param s].
func _player_flies(s: Ship) -> Character:
	var players: Players = galaxy.get_node("Players")
	if players.find_player_by_netid(1) == null:
		players.register_player("Me", "", 1)
	var pilot := s.spawn_crew(Character.pilot_data("Me", s.faction_id, 1, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = players.find_player_by_netid(1).player_id
	_sit(pilot, s, HelmCapability)
	return pilot


func _pilots(count: int) -> Array[Character]:
	var out: Array[Character] = []
	for i in count:
		var id := galaxy.ids.next_pilot()
		galaxy.state.air_groups.add(home.ship_id, "Wing", id)
		var c := home.spawn_crew(Character.pilot_data("Pilot %d" % id, ea.faction_id, 1, id))
		galaxy.state.air_groups.tag(c)
		out.append(c)
	return out


func _order() -> Objective:
	return EscortDuty.order_for(galaxy, ship.ship_id)


func test_a_player_asks_and_two_fighters_come() -> void:
	_pilots(3)
	home.comms.request_escort()  # The host's own call: the sender is this machine.
	assert_not_null(_order())
	assert_eq(_order().claims.size(), 2, "doctrine's most")
	assert_eq(_order().params.anchor_ship_id, home.ship_id)
	assert_eq(ship.comms.escort_from, home.ship_id)
	assert_string_contains(ship.comms.reply, "2 fighters")


func test_no_hostiles_need_be_remembered_but_patrols_come_first() -> void:
	_pilots(3)
	galaxy.state.objectives.post(Objective.Type.PATROL, 0, ea.faction_id, 2, {"anchor_ship_id": home.ship_id}, "Patrol")
	home.comms.request_escort()
	assert_eq(_order().claims.size(), 1, "the third")


func test_it_is_refused_with_a_reason() -> void:
	assert_eq(EscortRequest.refusal(galaxy, home, ship), "no fighters free")
	_pilots(4)
	assert_eq(EscortRequest.refusal(galaxy, home, ship), "")
	assert_ne(EscortRequest.refusal(galaxy, home, null), "")
	assert_ne(EscortRequest.refusal(galaxy, home, home), "", "a station needs none")
	assert_eq(EscortRequest.refusal(galaxy, other, ship), "nobody is in command")
	assert_string_contains(EscortRequest.refusal(galaxy, home, _shuttle(narn, Vector3(0, 0, -9000))), "side")
	assert_eq(EscortRequest.refusal(galaxy, home, _shuttle(ea, Vector3(0, 0, EscortRequest.RANGE + 1000))), "too far away")
	ea.doctrine.escort_fighters = 0
	assert_eq(EscortRequest.refusal(galaxy, home, ship), "sends no escorts")
	home.comms.request_escort()
	assert_null(_order())
	assert_string_contains(ship.comms.reply, "sends no escorts")


func test_a_ship_has_one_escort_at_a_time() -> void:
	_pilots(4)
	home.comms.request_escort()
	ship.comms.escort_from = 0  # As after boarding anew: the player's machine doesn't know.
	home.comms.request_escort()
	assert_eq(_order().claims.size(), 2)
	assert_string_contains(ship.comms.reply, "already")
	assert_eq(ship.comms.escort_from, home.ship_id, "it is told again")


func test_only_who_flies_the_ship_may_ask() -> void:
	_pilots(3)
	me.current_console.vacate()
	home.comms.request_escort()
	assert_null(_order())


func test_the_player_sends_them_home() -> void:
	var pilots := _pilots(2)
	home.comms.request_escort()
	other.comms.cancel_escort()
	assert_not_null(_order(), "not that station's to call off")
	home.comms.cancel_escort()
	assert_null(_order())
	assert_eq(ship.comms.escort_from, 0)
	for p in pilots:
		assert_eq(galaxy.state.objectives.claimed_by(p.pilot_id), [] as Array[Objective])
	home.comms.request_escort()
	assert_not_null(_order(), "and can ask again")


func test_the_player_is_told_when_they_are_gone() -> void:
	var pilots := _pilots(2)
	home.comms.request_escort()
	EscortDuty.lost(galaxy, pilots[0].pilot_id)
	assert_eq(ship.comms.escort_from, home.ship_id, "one is left")
	EscortDuty.lost(galaxy, pilots[1].pilot_id)
	assert_eq(ship.comms.escort_from, 0)


## The ship docks at Other and is stored there, its player aboard the station.
func _store_at_other() -> ObjectRecord:
	var record := ObjectRecord.new()
	record.kind = &"ship"
	record.content_id = SHUTTLE
	record.object_id = ship.ship_id
	ship.free()
	(other.get_component(ShipStorage) as ShipStorage).stored().append(record)
	var players: Players = galaxy.get_node("Players")
	me = other.spawn_crew(Character.pilot_data("Me", ea.faction_id, 1, galaxy.ids.next_pilot(),
			players.find_player_by_netid(1).player_id))
	return record


func test_they_go_home_when_the_ship_stays_docked_elsewhere() -> void:
	_pilots(2)
	home.comms.request_escort()
	var order := _order()
	_store_at_other()
	assert_false(EscortDuty.is_over(galaxy, order), "it may be trading")
	NetworkTime._tick += EscortDuty.IDLE_TICKS - 1
	assert_false(EscortDuty.is_over(galaxy, order))
	NetworkTime._tick += 1
	assert_true(EscortDuty.is_over(galaxy, order), "10 minutes: its player has left it there")
	EscortDuty.finish(galaxy, order)
	assert_string_contains(other.comms.reply, "goes home", "the player hears it aboard the station")


func test_they_go_home_when_the_player_is_gone() -> void:
	_pilots(2)
	home.comms.request_escort()
	var order := _order()
	me.player_connected = false
	assert_false(EscortDuty.is_over(galaxy, order), "they may come back")
	NetworkTime._tick += EscortDuty.IDLE_TICKS
	assert_true(EscortDuty.is_over(galaxy, order))


func test_flying_on_starts_the_ten_minutes_afresh() -> void:
	_pilots(2)
	home.comms.request_escort()
	galaxy.state.objectives.set_params(_order().id, {"idle_tick": 1})
	assert_false(EscortDuty.is_over(galaxy, _order()))
	assert_eq(_order().params.idle_tick, -1)


func test_the_player_is_reminded_on_launching_again() -> void:
	_pilots(2)
	home.comms.request_escort()
	var id := ship.ship_id
	_store_at_other()
	assert_eq(ShipLaunch.launch(other, me, galaxy.ids, id), "")
	ship = CrewOrders.ship_by_id(galaxy, "Here", id)
	assert_eq(ship.comms.escort_from, home.ship_id)


func test_a_player_has_one_escort_whatever_they_fly() -> void:
	_pilots(4)
	home.comms.request_escort()
	var first := _order()
	me.current_console.vacate()
	me.queue_free()
	ship = _shuttle(ea, Vector3(0, 0, -12_000))
	me = _player_flies(ship)
	home.comms.request_escort()
	assert_not_null(_order())
	assert_true(first.params.has("ended") or first.is_closed(), "the first is sent home")


func test_only_a_player_in_command_is_told_who_asked() -> void:
	_pilots(2)
	home.comms.request_escort()
	assert_eq(home.comms.reply, "", "an NPC commands")


func test_a_ship_docked_or_in_another_system_is_refused() -> void:
	_pilots(2)
	var elsewhere: System = preload("res://systems/system_template.tscn").instantiate()
	elsewhere.name = "Elsewhere"
	galaxy.zones.add_system(elsewhere)
	var far: Ship = Content.instantiate(SHUTTLE)
	far.ship_id = galaxy.ids.next_ship()
	far.faction_id = ea.faction_id
	elsewhere.add_ship(far)
	assert_eq(EscortRequest.refusal(galaxy, home, far), "not in this system")


func test_nobody_guards_a_ship_found_to_be_hostile() -> void:
	# An undercover player's cover, blown.
	_pilots(2)
	home.comms.request_escort()
	var order := _order()
	galaxy.factions.set_score(narn, ea, -30)
	ship.faction_id = narn.faction_id
	assert_true(EscortDuty.is_over(galaxy, order))
	EscortDuty.finish(galaxy, order)
	assert_eq(order.state, Objective.State.CANCELLED)


func test_a_disguised_ship_gets_the_escort_of_the_side_it_poses_as() -> void:
	# Owner, 2026-12-23: as docking does, until its cover is blown.
	_pilots(2)
	galaxy.factions.set_score(narn, ea, -30)
	ship.faction_id = narn.faction_id
	assert_ne(EscortRequest.refusal(galaxy, home, ship), "", "a Narn ship")
	ship.transponder.cover_faction_id = ea.faction_id
	home.comms.request_escort()
	var order := _order()
	assert_not_null(order)
	assert_false(EscortDuty.is_over(galaxy, order))
	ship.transponder.blow("scanned")
	assert_true(EscortDuty.is_over(galaxy, order))


func test_the_menu_offers_it_to_the_pilot_after_docking() -> void:
	var actions := func(target: SpaceObject) -> Array:
		return CommsMenu.options_for(me, target).map(func(o: Dictionary) -> String: return o.action)
	assert_eq(actions.call(home), ["request_docking", "request_escort"])
	ship.comms.escort_from = home.ship_id
	assert_eq(actions.call(home), ["request_docking", "cancel_escort"])
	assert_eq(actions.call(other), ["request_docking", "request_escort"])
	assert_does_not_have(actions.call(_shuttle(ea, Vector3(0, 0, -9000))), "request_escort", "no carrier")
	me.current_console.vacate()
	assert_eq(actions.call(home), ["request_docking"], "a passenger has no say")


func test_the_menu_sends_it() -> void:
	_pilots(2)
	galaxy.hud.get_node("CommsMenu")._send("request_escort", home)
	assert_not_null(_order())
	galaxy.hud.get_node("CommsMenu")._send("cancel_escort", home)
	assert_null(_order())
