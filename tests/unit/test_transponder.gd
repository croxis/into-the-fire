extends GutTest
## The hacked transponder (#61): the Raiders' two cargo shuttles pass for Earth
## Alliance ones to everyone but Raiders, until the cover is blown. The server
## keeps the truth, and no client outside the Raiders is ever sent it.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const STARFURY := &"b5:aurora_starfury"
const WATER := &"b5:water"
const FAR := Vector3(0, 0, 500_000)

var galaxy: Galaxy
var system: System
var ea: Faction
var raiders: Faction
var b5: Ship
var carrier: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	raiders = galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	carrier = _ship(&"b5:raider_carrier", raiders, FAR)


func _ship(content_id: StringName, side: Faction, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(content_id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = side.faction_id
	ship.global_position = at
	return ship


## A Raider shuttle passing for an Earth Alliance one.
func _shuttle(at := Vector3(0, 50_000, 0)) -> Ship:
	var ship := _ship(SHUTTLE, raiders, at)
	ship.transponder.cover_faction_id = ea.faction_id
	return ship


func _pilot(ship: Ship, side: Faction = null, wing_of := 0) -> Character:
	side = side if side else raiders
	var data := Character.pilot_data("Pilot %d" % galaxy.ids.next_pilot(), side.faction_id, 0, galaxy.ids.next_pilot())
	data["wing_carrier_id"] = wing_of
	data["wing"] = "Black" if wing_of else ""
	return ship.spawn_crew(data)


## A Raider shuttle's pilot, docked at Babylon 5 under cover.
func _docked_at_b5() -> Character:
	var shuttle := _shuttle()
	var id := _pilot(shuttle).pilot_id
	assert_eq(DockingPolicy.side_refusal(b5, shuttle), "", "Babylon 5 takes it")
	assert_true(DockingPolicy.bring_aboard(b5, shuttle))
	for c in b5.get_crew():
		if c.pilot_id == id:
			return c
	return null


func _record_in(ship: Ship) -> ObjectRecord:
	for hangar in ShipStorage.all_of(ship):
		for r in hangar.stored():
			if r.content_id == SHUTTLE:
				return r
	return null


# Who sees what ---------------------------------------------------------------

func test_everyone_but_raiders_sees_an_earth_alliance_ship() -> void:
	var shuttle := _shuttle()
	assert_eq(shuttle.faction, raiders, "the truth")
	assert_eq(shuttle.shown_faction_id, ea.faction_id, "what clients are sent")
	assert_eq(shuttle.faction_to(ea), ea)
	assert_eq(shuttle.faction_to(null), ea)
	assert_eq(shuttle.faction_to(raiders), raiders)
	assert_eq(ContactBrackets.side_of(shuttle, ea), ContactBrackets.Side.OWN, "the host's HUD too")
	assert_eq(ContactBrackets.side_of(shuttle, raiders), ContactBrackets.Side.OWN)


func test_a_shuttle_with_an_honest_transponder_shows_its_side() -> void:
	var shuttle := _ship(SHUTTLE, raiders, Vector3(0, 50_000, 0))
	assert_not_null(shuttle.transponder, "every shuttle's scene has one, so having it tells nothing")
	assert_eq(shuttle.shown_faction_id, raiders.faction_id)
	assert_eq(shuttle.transponder.get_state(), null, "nothing of it is synced to all")


func test_npcs_go_by_the_cover() -> void:
	var shuttle := _shuttle()
	var sentry := _pilot(_ship(STARFURY, ea, Vector3(0, 51_000, 0)), ea)
	var raider := _pilot(_ship(&"b5:raider_fighter", raiders, Vector3(0, 49_000, 0)))
	assert_false(Hostility.hostile_to(sentry, shuttle, false))
	assert_false(Hostility.hostile_to(raider, shuttle, false))
	b5.detected_ships.append(shuttle)
	ThreatAssessment.observe(b5, 1.0)
	assert_false(ea.contact_memory.has(shuttle.ship_id), "no threat to a commander")
	shuttle.transponder.blow("test")
	assert_true(Hostility.hostile_to(sentry, shuttle, false))
	assert_false(Hostility.hostile_to(raider, shuttle, false))
	ThreatAssessment.observe(b5, 2.0)
	assert_true(ea.contact_memory.has(shuttle.ship_id))


# What clients are sent --------------------------------------------------------

func test_no_synchronizer_sends_a_true_faction() -> void:
	var shuttle := _shuttle()
	var pilot := _pilot(shuttle)
	for node: Node in [shuttle, pilot]:
		var paths: Array = []
		for sync: MultiplayerSynchronizer in node.find_children("*", "MultiplayerSynchronizer", true, false):
			for path in sync.replication_config.get_properties():
				paths.append(String(path))
		assert_has(paths, ".:shown_faction_id", node.name)
		for hidden in [".:faction_id", ".:cover_faction_id", ".:wing", ".:wing_carrier_id", ".:rank"]:
			assert_does_not_have(paths, hidden, node.name)


func test_the_pilots_spawn_data_is_disguised() -> void:
	var shuttle := _shuttle()
	var data := Character.pilot_data("Spy", raiders.faction_id, 0, galaxy.ids.next_pilot())
	data.merge({"wing": "Black", "wing_carrier_id": carrier.ship_id, "cover_faction_id": 0, "bb_fighters_needed": 2})
	var pilot := shuttle.spawn_crew(data)
	assert_eq(data.faction_id, ea.faction_id, "Godot sends this dictionary to clients as it is now")
	assert_eq(data.wing, "")
	assert_eq(data.wing_carrier_id, 0)
	assert_false(data.has("cover_faction_id"))
	assert_false(data.has("bb_fighters_needed"))
	assert_eq(pilot.faction, raiders, "the server's character is a Raider")
	assert_eq(pilot.wing, "Black")
	assert_eq(pilot.shown_faction_id, ea.faction_id)
	assert_eq(pilot.shown_wing, "")
	assert_eq(pilot.shown_wing_carrier_id, 0)
	assert_eq(pilot.faction_to(ea), ea)
	assert_eq(pilot.faction_to(raiders), raiders)


## An undercover Raider of a rank no other number here has, in the wing of the carrier.
func _spy() -> Dictionary:
	ea.ranks = PackedStringArray(["Crewman", "Lieutenant"])
	ea.rank_titles = PackedStringArray(["Crewman", "Lt"])
	raiders.ranks = PackedStringArray(["Recruit", "Lieutenant"])
	raiders.rank_titles = PackedStringArray(["Recruit", "Lt"])
	var data := Character.pilot_data("Spy", raiders.faction_id, 0, galaxy.ids.next_pilot(), 0, 9797)
	data.merge({"wing": "Black", "wing_carrier_id": carrier.ship_id})
	return {"data": data, "pilot": _shuttle().spawn_crew(data)}


func test_a_real_rank_under_cover_is_in_nothing_other_clients_are_sent() -> void:
	var spy := _spy()
	var pilot: Character = spy.pilot
	assert_eq(pilot.rank, 9797, "the server's own")
	assert_does_not_have(spy.data.values(), 9797, "the spawn data")
	var synced := []
	for sync: MultiplayerSynchronizer in pilot.find_children("*", "MultiplayerSynchronizer", true, false):
		var root := sync.get_node(sync.root_path)
		for path in sync.replication_config.get_properties():
			synced.append(root.get_node(NodePath(path.get_concatenated_names())).get_indexed(
					NodePath(":" + path.get_concatenated_subnames())))
	assert_gt(synced.size(), 8, "found what is synced")
	assert_does_not_have(synced, 9797, "the synchronizers")
	var mate := _pilot(carrier)
	for told: Dictionary in [galaxy.covers.data_for(ea), galaxy.covers.data_to(mate)]:
		assert_false(var_to_str(told).contains("9797"), "the cover book, to their own side too")
	assert_eq(galaxy.covers.data_to(pilot).own_rank, [pilot.pilot_id, 9797], "only their own player")
	assert_false(galaxy.covers.data_to(mate).has("own_rank"), "who has no cover")


func test_under_cover_they_show_the_covers_lowest_title() -> void:
	var pilot: Character = _spy().pilot
	pilot.rank = 1
	assert_eq(pilot.titled_name(), "Crewman Spy")
	assert_eq(ContactBrackets.label_of(pilot.current_ship), "Crewman Spy")
	pilot.current_ship.transponder.blow("test")
	assert_eq(pilot.titled_name(), "Lt Spy", "everyone knows now")
	assert_eq(pilot.shown_rank, 1)


func test_a_promotion_under_cover_reaches_only_their_own_player() -> void:
	var pilot: Character = _spy().pilot
	galaxy.covers.dirty = false
	pilot.rank = 1
	assert_true(galaxy.covers.dirty, "the book is sent again")
	assert_eq(pilot.shown_rank, 0)


func test_their_own_client_keeps_the_real_rank_over_what_is_synced() -> void:
	# Plays the client: what the synchronizers set, then the book, then a sync after it.
	var mine := _pilot(_ship(SHUTTLE, ea, Vector3(0, 50_000, 0)), ea)
	var other := _pilot(b5, ea)
	galaxy.covers.receive({"ships": {}, "pilots": {}, "own_rank": [mine.pilot_id, 3]})
	assert_eq(mine.rank, 3)
	mine.shown_rank = 0
	assert_eq(mine.rank, 3)
	other.shown_rank = 2
	assert_eq(other.rank, 2, "anyone else's is as sent")
	galaxy.covers.receive({"ships": {}, "pilots": {}})
	mine.shown_rank = 1
	assert_eq(mine.rank, 1, "no cover any more")


func test_an_honest_pilots_spawn_data_is_untouched_but_for_the_key() -> void:
	var fury := _ship(STARFURY, ea, Vector3(0, 50_000, 0))
	var data := Character.pilot_data("Ivanova", ea.faction_id, 0, galaxy.ids.next_pilot())
	data.merge({"wing": "Alpha", "wing_carrier_id": b5.ship_id, "cover_faction_id": 0})
	fury.spawn_crew(data)
	assert_eq(data.wing, "Alpha")
	assert_eq(data.faction_id, ea.faction_id)
	assert_false(data.has("cover_faction_id"), "its being there would say somebody has one")


func test_a_lost_contact_is_reported_under_its_cover() -> void:
	assert_eq(FogOfWar.contact_data(_shuttle(), 1).faction_id, ea.faction_id)


func test_the_join_snapshot_names_no_members() -> void:
	raiders.member_ids.append(77)
	raiders.leader_id = 77
	for entry: Dictionary in WorldReplicator.snapshot_of(galaxy.factions).factions.factions:
		assert_false(entry.has("member_ids"))
		assert_false(entry.has("leader_id"))
		assert_false(entry.has("leader_player_id"))
	assert_has(raiders.member_ids, 77, "the server's own stay")


func test_only_their_own_side_is_told_the_truth() -> void:
	var shuttle := _shuttle()
	var pilot := _pilot(shuttle, raiders, carrier.ship_id)
	assert_eq(galaxy.covers.data_for(ea), {"ships": {}, "pilots": {}})
	assert_eq(galaxy.covers.data_for(null), {"ships": {}, "pilots": {}})
	var told := galaxy.covers.data_for(raiders)
	assert_eq(told.ships, {shuttle.ship_id: [raiders.faction_id, ea.faction_id, false]})
	assert_eq(told.pilots, {pilot.pilot_id: [raiders.faction_id, ea.faction_id, carrier.ship_id, "Black"]})


func test_a_raiders_client_puts_the_truth_over_what_is_synced() -> void:
	# Plays both parts in one process: what the synchronizers set, then the book.
	var told := galaxy.covers.data_for(raiders)
	var shuttle := _ship(SHUTTLE, ea, Vector3(0, 50_000, 0))
	var pilot := _pilot(shuttle, ea)
	told.ships[shuttle.ship_id] = [raiders.faction_id, ea.faction_id, false]
	told.pilots[pilot.pilot_id] = [raiders.faction_id, ea.faction_id, carrier.ship_id, "Black"]
	galaxy.covers.receive(told)
	assert_eq(shuttle.faction, raiders)
	assert_eq(shuttle.faction_to(ea), ea, "it knows its cover: Babylon 5 can be asked to dock")
	assert_true(CommsMenu.is_carrier_for(b5, shuttle))
	assert_eq(pilot.faction, raiders)
	assert_eq(pilot.wing, "Black")
	shuttle.shown_faction_id = ea.faction_id  # A sync after it.
	pilot.shown_faction_id = ea.faction_id
	pilot.shown_wing = ""
	assert_eq(shuttle.faction, raiders)
	assert_eq(pilot.faction, raiders)
	assert_eq(pilot.wing, "Black")


func test_another_sides_client_has_only_what_is_shown() -> void:
	var shuttle := _ship(SHUTTLE, ea, Vector3(0, 50_000, 0))
	galaxy.covers.receive({"ships": {}, "pilots": {}})
	shuttle.shown_faction_id = raiders.faction_id  # Its cover was blown.
	assert_eq(shuttle.faction, raiders)


# Docking and trade -----------------------------------------------------------

func test_a_raider_docks_at_babylon_5_and_sells() -> void:
	var market := b5.get_component(Market) as Market
	market.open({WATER: 1000} as Dictionary[StringName, int], {WATER: 100} as Dictionary[StringName, int])
	galaxy.state.economy.ledger.mint(market.fund(), 100_000, "test")
	var pilot := _docked_at_b5()
	assert_not_null(pilot, "aboard")
	assert_eq(pilot.faction, raiders)
	assert_eq(pilot.shown_faction_id, ea.faction_id, "still under cover on the station")
	assert_eq(b5.ready_room().refusal(pilot), "", "may wait in the ready room")
	assert_ne((b5.get_node("Consoles").get_children().filter(func(n: Node) -> bool:
			return n is Console and n != b5.ready_room())[0] as Console).refusal(pilot), "", "but no other console")
	var record := _record_in(b5)
	record.object_id = record.object_id if record.object_id else galaxy.ids.next_ship()
	record.cargo = ObjectRecord.Cargo.new()
	record.cargo.units = {WATER: 40}
	record.cargo.lots.assign([CargoPayers.wallet_payer(pilot).with(WATER, 40, 0)])
	assert_eq(market.trade(pilot, WATER, 40, true, 0, false, record.object_id), "")
	assert_gt(galaxy.state.economy.wallet_of(pilot).balance, 0, "paid")


func test_it_leaves_babylon_5_in_the_shuttle_still_under_cover() -> void:
	var pilot := _docked_at_b5()
	var id := pilot.pilot_id
	assert_eq(ShipLaunch.launch(b5, pilot, galaxy.ids, _record_in(b5).object_id), "")
	var flown := galaxy.zones.character_by_pilot_id(id)
	assert_eq(flown.current_ship.faction, raiders)
	assert_eq(flown.current_ship.shown_faction_id, ea.faction_id)
	assert_eq(flown.shown_faction_id, ea.faction_id)


## A container with water in it, 200 m from [param ship].
func _container_by(ship: Ship) -> DumpedCargo:
	var container: SpaceObject = Content.instantiate(&"b5:cargo_container")
	container.position = ship.global_position + Vector3(200, 0, 0)
	system.add_object(container)
	container.cargo.add(WATER, 10)
	return container.get_component(DumpedCargo)


func test_seen_collecting_dumped_cargo_it_is_blown() -> void:
	# Owner, 2026-12-31: for raids through the gate; anyone's, a player's too.
	b5.global_position = Vector3(0, 9_000_000, 0)
	var shuttle := _shuttle()
	var victim := _ship(SHUTTLE, ea, shuttle.global_position + Vector3(0, 2000, 0))
	victim.name = "Victim"
	var pilot := _pilot(shuttle)
	pilot._player_pilot_id = 5
	pilot.multiplayer_id = 1  # The host's own, so it is told here.
	_container_by(shuttle).request_from(shuttle)
	assert_eq(shuttle.cargo.units(WATER), 10, "it has the cargo all the same")
	assert_true(shuttle.transponder.blown)
	assert_eq(pilot.shown_faction_id, raiders.faction_id)
	assert_string_contains(shuttle.comms.reply, "Victim saw you")
	assert_string_contains(shuttle.comms.reply, "Picked up 10 Water")


func test_unseen_or_seen_by_its_own_side_it_collects_under_cover() -> void:
	b5.global_position = Vector3(0, 9_000_000, 0)
	var shuttle := _shuttle()
	_ship(&"b5:raider_fighter", raiders, shuttle.global_position + Vector3(0, 2000, 0))
	_container_by(shuttle).pick_up(shuttle)
	assert_eq(shuttle.cargo.units(WATER), 10)
	assert_false(shuttle.transponder.blown)


func test_a_refused_pick_up_gives_nothing_away() -> void:
	b5.global_position = Vector3(0, 9_000_000, 0)
	var shuttle := _shuttle()
	_ship(SHUTTLE, ea, shuttle.global_position + Vector3(0, 2000, 0))
	shuttle.linear_velocity = Vector3(0, 0, 100)
	_container_by(shuttle).pick_up(shuttle)
	assert_eq(shuttle.cargo.units(WATER), 0, "too fast")
	assert_false(shuttle.transponder.blown)


func test_a_blown_shuttle_is_turned_away() -> void:
	var shuttle := _shuttle()
	var pilot := _pilot(shuttle)
	shuttle.transponder.blow("test")
	assert_eq(shuttle.shown_faction_id, raiders.faction_id)
	assert_eq(pilot.shown_faction_id, raiders.faction_id)
	assert_ne(DockingPolicy.side_refusal(b5, shuttle), "")


func test_a_ship_sold_with_one_keeps_it() -> void:
	var pilot := _docked_at_b5()
	var record := _record_in(b5)
	record.ownership = ShipOwnership.for_owner(pilot)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.ledger.account(Account.Owner.STATION, b5.ship_id,
			Account.FUND_OPERATING), 10_000_000, "test")
	assert_eq(ShipSales.sell(b5, pilot, record.object_id), "")
	assert_not_null(record.transponder, "still fitted (owner, 2026-12-22)")
	if record.transponder:
		assert_eq(record.transponder.faction_id, ea.faction_id)


func test_a_cover_of_its_own_side_hides_nothing() -> void:
	# An Earth Alliance pilot bought a shuttle that Raiders sold.
	var shuttle := _ship(SHUTTLE, ea, Vector3(0, 50_000, 0))
	shuttle.transponder.cover_faction_id = ea.faction_id
	assert_eq(shuttle.transponder.cover(), Transponder.NOBODY)
	assert_eq(_pilot(shuttle, ea, b5.ship_id).shown_wing, "Black", "its pilot's wing still shows")
	var raider := _ship(&"b5:raider_fighter", raiders, shuttle.global_position + Vector3(100, 0, 0))
	raider.sensor_check(shuttle)
	assert_false(shuttle.transponder.blown, "no cover to blow")


func test_goods_contracts_open_to_outsiders_take_a_cover() -> void:
	var o := Objective.new()
	o.faction_id = ea.faction_id
	assert_false(ObjectiveBoard._in_scope(o, raiders, galaxy.factions, 0, ea), "never one of theirs")
	o.open_to_outsiders = true
	assert_false(ObjectiveBoard._in_scope(o, raiders, galaxy.factions, 0, ea), "a job is claimed, not delivered")
	o.type = Objective.Type.TRADE
	o.units = 10
	assert_true(o.is_contract())
	assert_false(ObjectiveBoard._in_scope(o, raiders, galaxy.factions))
	assert_true(ObjectiveBoard._in_scope(o, raiders, galaxy.factions, 0, ea))


func test_refusing_the_docked_shuttle_to_a_station_pilot_gives_nothing_away() -> void:
	_docked_at_b5()
	var ea_pilot := _pilot(b5, ea)
	var ours := ShipOwnership.for_owner(_pilot(b5, ea))
	assert_eq(ShipLaunch.pick_craft(b5, ea_pilot, _record_in(b5).object_id).get("why"),
			AccessRules.refusal(ea_pilot, ours), "as for someone's own ship")


# Blown -----------------------------------------------------------------------

func test_a_fighter_close_by_reads_the_leak() -> void:
	var shuttle := _shuttle()
	var fury := _ship(STARFURY, ea, shuttle.global_position + Vector3(510, 0, 0))
	fury.sensor_check(shuttle)
	assert_false(shuttle.transponder.blown, "510 m")
	fury.global_position = shuttle.global_position + Vector3(490, 0, 0)
	fury.sensor_check(shuttle)
	assert_true(shuttle.transponder.blown, "490 m")


func test_warships_read_it_and_stations_and_shuttles_do_not() -> void:
	var shuttle := _shuttle(Vector3(0, 0, 300))
	b5.sensor_check(shuttle)
	assert_false(shuttle.transponder.blown, "a station takes any ID at its word")
	_ship(SHUTTLE, ea, Vector3(0, 0, 350)).sensor_check(shuttle)
	assert_false(shuttle.transponder.blown)
	_ship(&"b5:raider_fighter", raiders, Vector3(0, 0, 350)).sensor_check(shuttle)
	assert_false(shuttle.transponder.blown, "its own side")
	_ship(&"b5:hyperion", ea, Vector3(0, 0, 700)).sensor_check(shuttle)
	assert_true(shuttle.transponder.blown)


func test_attacking_blows_it() -> void:
	var shuttle := _shuttle()
	Transponder.attacked(shuttle, carrier)
	assert_false(shuttle.transponder.blown, "not one of its own")
	Transponder.attacked(shuttle, b5)
	assert_true(shuttle.transponder.blown)


func test_docking_unseen_with_a_raider_carrier_restores_it() -> void:
	var shuttle := _shuttle(FAR + Vector3(0, 0, -300))
	shuttle.transponder.blow("test")
	_pilot(shuttle)
	b5.global_position = Vector3(0, 9_000_000, 0)  # Out of sight.
	assert_true(DockingPolicy.bring_aboard(carrier, shuttle))
	assert_false(_record_in(carrier).transponder.blown)
	assert_eq(_record_in(carrier).transponder.faction_id, ea.faction_id)
	assert_eq(carrier.get_crew()[0].cover_faction_id, 0, "no cover needed at home")


func test_docking_with_babylon_5_does_not_restore_it() -> void:
	var shuttle := _shuttle()
	shuttle.transponder.blow("test")
	assert_true(DockingPolicy.bring_aboard(b5, shuttle), "without asking the policy")
	assert_true(_record_in(b5).transponder.blown)


func test_seen_docking_with_a_raider_carrier_blows_it() -> void:
	b5.global_position = Vector3(0, 9_000_000, 0)
	_ship(STARFURY, ea, FAR + Vector3(0, 0, -1500))
	var shuttle := _shuttle(FAR + Vector3(0, 0, -300))
	assert_true(DockingPolicy.bring_aboard(carrier, shuttle))
	assert_true(_record_in(carrier).transponder.blown, "until it docks again, unseen")


func _launch_shuttle() -> Ship:
	var record := ObjectRecord.new()
	record.kind = &"ship"
	record.content_id = SHUTTLE
	record.object_id = galaxy.ids.next_ship()
	record.transponder = ObjectRecord.Cover.new()
	record.transponder.faction_id = ea.faction_id
	ShipStorage.all_of(carrier)[0].put(record)
	var pilot := _pilot(carrier)
	var id := pilot.pilot_id
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids, record.object_id), "")
	return galaxy.zones.character_by_pilot_id(id).current_ship


func test_leaving_a_raider_carrier_unseen_keeps_it() -> void:
	b5.global_position = Vector3(0, 9_000_000, 0)
	var shuttle := _launch_shuttle()
	assert_eq(shuttle.shown_faction_id, ea.faction_id)
	assert_eq(shuttle.get_crew()[0].shown_faction_id, ea.faction_id)


func test_seen_leaving_a_raider_carrier_blows_it() -> void:
	b5.global_position = Vector3(0, 9_000_000, 0)
	_ship(STARFURY, ea, FAR + Vector3(0, 0, -1500))
	var shuttle := _launch_shuttle()
	assert_true(shuttle.transponder.blown)
	assert_eq(shuttle.get_crew()[0].shown_faction_id, raiders.faction_id)


# Kept ------------------------------------------------------------------------

func test_it_goes_with_the_ship_to_another_zone() -> void:
	var other: System = preload("res://systems/system_template.tscn").instantiate()
	other.name = "other"
	galaxy.zones.add_system(other)
	var shuttle := _shuttle()
	var id := _pilot(shuttle).pilot_id
	var moved := ZoneTransfer.move(shuttle, other, Transform3D(), Vector3.ZERO, Vector3.ZERO)
	assert_eq(moved.faction, raiders)
	assert_eq(moved.shown_faction_id, ea.faction_id)
	assert_eq(galaxy.zones.character_by_pilot_id(id).shown_faction_id, ea.faction_id)
	moved.transponder.blow("test")
	assert_true(ZoneTransfer.move(moved, system, Transform3D(Basis(), Vector3(0, 60_000, 0)), Vector3.ZERO,
			Vector3.ZERO).transponder.blown)


func test_it_is_saved_with_the_ship() -> void:
	var shuttle := _shuttle()
	shuttle.transponder.blow("test")
	var honest := _ship(SHUTTLE, ea, Vector3(0, 70_000, 0))
	var store := SqliteSaveStore.new()
	store.open(":memory:")
	assert_eq(store.transaction(ObjectSave.new().statements([shuttle.to_record(), honest.to_record()] as Array[ObjectRecord])), OK)
	var back := ObjectSave.load_from(store).records
	store.close()
	assert_eq(back[0].transponder.faction_id, ea.faction_id)
	assert_true(back[0].transponder.blown)
	assert_eq(back[0].faction_id, raiders.faction_id)
	assert_null(back[1].transponder)


func test_a_pilot_under_cover_on_a_station_is_journalled_so() -> void:
	var pilot := _docked_at_b5()
	pilot._player_pilot_id = 5
	var store := SqliteSaveStore.new()
	store.open(":memory:")
	assert_eq(store.transaction(PlayerJournal.new().statements(galaxy, 10)), OK)
	var rows := PlayerJournal.load_from(store)
	store.close()
	assert_eq(rows.size(), 1)
	assert_eq(rows[0].cover_faction_id, ea.faction_id)
	assert_eq(rows[0].faction_id, raiders.faction_id)
	b5.get_node("Crew").remove_passenger(pilot)
	pilot.free()
	var back := PlayerJournal.new().restore(galaxy, rows)
	assert_eq(back.size(), 1)
	assert_eq(back[0].shown_faction_id, ea.faction_id)


func test_an_older_save_gains_the_columns() -> void:
	var store := SqliteSaveStore.new()
	store.open(":memory:")
	store.transaction([["CREATE TABLE objects (id BIGINT PRIMARY KEY)"],
			["CREATE TABLE player_characters (player_id BIGINT PRIMARY KEY)"],
			["INSERT INTO player_characters VALUES (3)"],
			["CREATE TABLE object_hangar_replacing (object_id BIGINT)"], store.version_statement(14)])
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.query("SELECT cover_faction_id FROM player_characters"), [{"cover_faction_id": 0}])
	assert_true(store.has_column("object_hangar_replacing", "cover_faction_id"))
	assert_true(store.has_table("object_transponder"))
	store.close()


func test_a_lost_ones_replacement_is_fitted_too() -> void:
	b5.global_position = Vector3(0, 9_000_000, 0)
	var shuttle := _launch_shuttle()
	var hangar := ShipStorage.all_of(carrier)[0]
	shuttle.destroy()
	assert_eq(hangar.replacements().size(), 1)
	hangar.arrive(hangar.replacements()[0])
	assert_eq(_record_in(carrier).transponder.faction_id, ea.faction_id)
