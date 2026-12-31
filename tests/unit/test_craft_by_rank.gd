extends GutTest
## Which craft a player of a military may take, by rank (#112; owner, 2026-12-30): below Ensign
## only the fighter assigned to them, from Ensign up also any unassigned small craft of their
## side, but none a pilot is about to launch in. In the Sandbox, where Earthforce and Babylon 5
## (owner, 2026-12-31) are militaries. Raiders, and the other factions, take what they did.

const STARFURY := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const PEER := 0  # Nobody connected: no RPC is sent.
const RESERVED := "reserved for a pilot about to launch"

enum Rank { CREWMAN, PETTY_OFFICER, ENSIGN, LIEUTENANT }

var galaxy: Galaxy
var earthforce: Faction
var b5: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.start_new_world()  # The Sandbox, the default.
	earthforce = galaxy.factions.find_by_name("Earthforce")
	b5 = _ship_named("Babylon 5")
	ShipStorage.number_stored([b5] as Array[SpaceObject], galaxy.ids)


func after_each() -> void:
	NetworkTime._tick = 0


func _ship_named(title: String) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.name == title:
				return ship
	return null


func _join(base: Ship, rank: int, player_id := 7, faction := earthforce) -> Character:
	var who := galaxy.spawns.enter_world(base, "Player %d" % player_id, faction, PEER, player_id)
	who.rank = rank
	return who


func _stored(base: Ship, id: StringName) -> Array[ObjectRecord]:
	var out: Array[ObjectRecord] = []
	for hangar in ShipStorage.all_of(base):
		out.append_array(hangar.stored().filter(func(r: ObjectRecord) -> bool: return r.content_id == id))
	return out


func _owner(base: Ship, record: ObjectRecord) -> ShipOwnership:
	return StoredHold.ownership_of(base, record)


func _rows(base: Ship, who: Character) -> Array[Dictionary]:
	return ShipLaunch.choices_for(base, who, galaxy.ids)


func _ids(rows: Array[Dictionary]) -> Array:
	return rows.map(func(r: Dictionary) -> int: return r.id)


func _picks(base: Ship, who: Character, record: ObjectRecord) -> String:
	return ShipLaunch.pick_craft(base, who, record.object_id).get("why", "")


## An NPC pilot of [param base]'s air group aboard with an order to fly out.
func _npc_with_orders(base: Ship, type := Objective.Type.PATROL, params := {}) -> Character:
	for c in CommanderReinforce.wing_aboard(base):
		var board := galaxy.state.objectives
		if board.claimed_by(c.pilot_id).is_empty() and board.assigned_to(c.pilot_id).is_empty():
			board.assign(type, 0, c.pilot_id, base.faction_id, params, "Fly")
			return c
	return null


# Each rank ---------------------------------------------------------------------

func test_a_crewman_and_a_petty_officer_fly_only_their_own() -> void:
	for rank: int in [Rank.CREWMAN, Rank.PETTY_OFFICER]:
		var who := _join(b5, rank, 7 + rank)
		var rows := _rows(b5, who)
		assert_eq(rows.size(), 1, "rank %d" % rank)
		assert_true(rows[0].get("assigned", false))
		var shuttle := _stored(b5, SHUTTLE)[0]
		assert_eq(ShipLaunch.launch(b5, who, galaxy.ids, shuttle.object_id), "not assigned to you")
		assert_eq(StoredHold.find(b5, who, shuttle.object_id).get("why", ""), "not assigned to you", "nor its hold")


func test_from_ensign_up_any_unassigned_craft_too() -> void:
	for rank: int in [Rank.ENSIGN, Rank.LIEUTENANT]:
		var who := _join(b5, rank, 7 + rank)
		var rows := _rows(b5, who)
		assert_true(rows[0].get("assigned", false), "their own first: what Launch takes with nothing picked")
		var kinds := rows.map(func(r: Dictionary) -> String: return r.content_id)
		assert_has(kinds, String(SHUTTLE))
		assert_eq(kinds.count(String(STARFURY)), _stored(b5, STARFURY).filter(func(r: ObjectRecord) -> bool:
				return _owner(b5, r).assigned_pilot_id in [0, who.pilot_id]).size())


func test_the_server_launches_an_ensign_in_a_shuttle() -> void:
	var id := _join(b5, Rank.ENSIGN).pilot_id
	var shuttle := _stored(b5, SHUTTLE)[0]
	assert_eq(ShipLaunch.launch(b5, galaxy.zones.character_by_pilot_id(id), galaxy.ids, shuttle.object_id), "")
	var ship := galaxy.zones.character_by_pilot_id(id).current_ship
	assert_eq(ship.ship_id, shuttle.object_id)
	assert_eq(ship.ownership.assigned_pilot_id, 0, "still anyone's once it is back")
	assert_true(_stored(b5, STARFURY).any(func(r: ObjectRecord) -> bool:
			return _owner(b5, r).assigned_pilot_id == id), "their Starfury is kept for them")


func test_with_nothing_picked_an_ensign_launches_in_their_own() -> void:
	var who := _join(b5, Rank.ENSIGN)
	var picked: ObjectRecord = ShipLaunch.pick_craft(b5, who).record
	assert_eq(_owner(b5, picked).assigned_pilot_id, who.pilot_id)


func test_an_ensign_takes_craft_of_another_faction_on_their_side() -> void:
	var europa := _ship_named("Europa Trade Station")
	assert_eq(europa.faction.resource_name, "Jovian Colonies")
	ShipStorage.number_stored([europa] as Array[SpaceObject], galaxy.ids)
	var shuttle := _stored(europa, SHUTTLE)[0]
	assert_eq(_picks(europa, _join(europa, Rank.ENSIGN), shuttle), "")
	assert_eq(_picks(europa, _join(europa, Rank.PETTY_OFFICER, 8), shuttle), "not assigned to you")


func test_an_ensign_takes_no_ones_own() -> void:
	var who := _join(b5, Rank.ENSIGN)
	var other := _join(b5, Rank.CREWMAN, 8)
	var theirs: ObjectRecord = ShipLaunch.pick_craft(b5, other).record
	assert_eq(_picks(b5, who, theirs), "assigned to another pilot")
	var shuttles := _stored(b5, SHUTTLE)
	shuttles[0].ownership = ShipOwnership.for_owner(other)
	assert_eq(_picks(b5, who, shuttles[0]), "not yours", "a private ship")
	var company := galaxy.factions.find_by_name("Interplanetary Expeditions")
	shuttles[1].ownership = ShipOwnership.for_faction(company.faction_id)
	assert_eq(_picks(b5, who, shuttles[1]), "Interplanetary Expeditions's", "a trading company's")
	var raiders := galaxy.factions.find_by_name("Raiders")
	shuttles[2].ownership = ShipOwnership.for_faction(raiders.faction_id)
	assert_eq(_picks(b5, who, shuttles[2]), "not yours", "another side's")


func test_raiders_and_the_others_take_what_they_did() -> void:
	var carrier := _ship_named("Raider Carrier")
	ShipStorage.number_stored([carrier] as Array[SpaceObject], galaxy.ids)
	var recruit := _join(carrier, 0, 7, galaxy.factions.find_by_name("Raiders"))
	_npc_with_orders(carrier)
	assert_eq(_rows(carrier, recruit).size(), _stored(carrier, &"b5:raider_fighter").size()
			+ _stored(carrier, SHUTTLE).size(), "all of them, whoever is about to launch")
	var civilian := _join(b5, 0, 8, galaxy.factions.find_by_name("Earth Alliance"))
	assert_eq(_picks(b5, civilian, _stored(b5, SHUTTLE)[0]), "", "no military, no ranks for it")


func test_babylon_5s_players_follow_the_ranks_too() -> void:
	var station := galaxy.factions.find_by_name("Babylon 5")
	var shuttle := _stored(b5, SHUTTLE)[0]
	for rank: int in [Rank.CREWMAN, Rank.PETTY_OFFICER]:
		var who := _join(b5, rank, 7 + rank, station)
		var rows := _rows(b5, who)
		assert_eq(rows.size(), 1, "rank %d" % rank)
		assert_true(rows[0].get("assigned", false), "a Starfury of their own")
		assert_eq(ShipLaunch.launch(b5, who, galaxy.ids, shuttle.object_id), "not assigned to you")
	var ensign := _join(b5, Rank.ENSIGN, 9, station)
	assert_true(_rows(b5, ensign)[0].get("assigned", false))
	assert_eq(_picks(b5, ensign, shuttle), "")
	assert_string_contains((b5.get_node("Consoles/StationCommand") as Console).refusal(ensign), "needs rank",
			"nor any console now, as Earthforce's")


# Pilots about to launch ----------------------------------------------------------

func test_a_fighter_is_kept_for_each_npc_with_orders() -> void:
	var who := _join(b5, Rank.ENSIGN)
	var before := _ids(_rows(b5, who))
	var first := _npc_with_orders(b5)
	var takes := ShipLaunch.choose_craft(b5, first)
	assert_has(before, takes, "free until then")
	assert_does_not_have(_ids(_rows(b5, who)), takes)
	assert_eq(ShipLaunch.launch(b5, who, galaxy.ids, takes), RESERVED, "the server says so too")
	assert_not_null(_npc_with_orders(b5))
	assert_eq(_rows(b5, who).size(), before.size() - 2, "one each")
	assert_eq(ShipLaunch.choose_craft(b5, first), takes, "and the pilot still gets it")


func test_a_cargo_runs_shuttle_is_kept_for_it() -> void:
	var who := _join(b5, Rank.ENSIGN)
	var shuttles := _stored(b5, SHUTTLE)
	_npc_with_orders(b5, Objective.Type.CARGO_RUN, {"craft_id": shuttles[2].object_id})
	assert_eq(_picks(b5, who, shuttles[2]), RESERVED)
	assert_ne(StoredHold.find(b5, who, shuttles[2].object_id).get("why", ""), "", "nor is its hold theirs to trade with")
	assert_eq(_picks(b5, who, shuttles[0]), "")
	_npc_with_orders(b5, Objective.Type.CARGO_RUN, {"craft_id": 0})
	assert_eq(_picks(b5, who, shuttles[0]), RESERVED, "one for the run that has still to pick")
	assert_eq(_picks(b5, who, shuttles[1]), "")


func test_the_first_to_ask_for_a_craft_keeps_it_while_they_wait() -> void:
	var ann := _join(b5, Rank.ENSIGN, 7)
	var bob := _join(b5, Rank.ENSIGN, 8)
	var shuttle := _stored(b5, SHUTTLE)[0]
	b5.deck.queue_launch(ann, shuttle.object_id)
	assert_eq(_picks(b5, bob, shuttle), RESERVED)
	assert_eq(_picks(b5, ann, shuttle), "")
	var npc := _npc_with_orders(b5)
	var fighter := ShipLaunch.choose_craft(b5, npc)
	b5.deck.cancel_launch(ann)
	assert_eq(_picks(b5, bob, shuttle), "", "free again")
	galaxy.state.objectives.cancel(galaxy.state.objectives.assigned_to(npc.pilot_id)[0].id)
	b5.deck.queue_launch(ann, fighter)
	npc = _npc_with_orders(b5)
	assert_eq(_picks(b5, ann, _stored(b5, STARFURY).filter(func(r: ObjectRecord) -> bool:
			return r.object_id == fighter)[0]), "", "an NPC's orders since don't take it from her")


func test_two_npcs_waiting_with_the_same_pick_keep_two() -> void:
	var who := _join(b5, Rank.ENSIGN)
	var before := _rows(b5, who).size()
	var fighter := ShipLaunch.choose_craft(b5, _npc_with_orders(b5))
	for c in CommanderReinforce.wing_aboard(b5):
		if not galaxy.state.objectives.assigned_to(c.pilot_id).is_empty():
			b5.deck.queue_launch(c, fighter)
	b5.deck.queue_launch(_npc_with_orders(b5), fighter)
	assert_eq(_rows(b5, who).size(), before - 2)


func test_a_run_without_a_shuttle_keeps_one_of_the_stations_own() -> void:
	var who := _join(b5, Rank.ENSIGN)
	var shuttles := _stored(b5, SHUTTLE)
	shuttles[0].ownership = ShipOwnership.for_faction(earthforce.faction_id, _ship_named("EASS Hyperion").ship_id)
	_npc_with_orders(b5, Objective.Type.CARGO_RUN, {"craft_id": 0})
	assert_eq(_picks(b5, who, shuttles[0]), "", "a visitor's: no run takes it")
	assert_eq(_picks(b5, who, shuttles[1]), RESERVED)


func test_who_left_the_ready_room_keeps_nothing() -> void:
	var ann := _join(b5, Rank.ENSIGN, 7)
	var bob := _join(b5, Rank.ENSIGN, 8)
	var shuttle := _stored(b5, SHUTTLE)[0]
	b5.deck.queue_launch(ann, shuttle.object_id)
	assert_eq(_picks(b5, bob, shuttle), RESERVED)
	ann.current_console.vacate(ann)
	assert_eq(_picks(b5, bob, shuttle), "")


func test_a_waiting_launch_is_checked_again_as_it_goes() -> void:
	var who := _join(b5, Rank.ENSIGN)
	var shuttle := _stored(b5, SHUTTLE)[0]
	b5.deck.queue_launch(who, shuttle.object_id)
	who.rank = Rank.PETTY_OFFICER
	assert_eq(b5.deck._launch(who), "")
	assert_eq(who.current_ship, b5, "given up, not launched")
	assert_eq(b5.deck.launches_waiting(), 0)
	assert_has(_stored(b5, SHUTTLE), shuttle)


func test_a_shuttle_bought_for_a_player_is_not_what_launch_takes() -> void:
	for title: String in ["Earthforce", "Babylon 5"]:
		var who := _join(b5, Rank.ENSIGN, 7 if title == "Earthforce" else 8, galaxy.factions.find_by_name(title))
		var usual: ObjectRecord = ShipLaunch.pick_craft(b5, who).record
		var bought := _stored(b5, SHUTTLE)[0 if title == "Earthforce" else 1]
		bought.ownership = ShipOwnership.for_faction(who.faction_id, b5.ship_id)
		bought.ownership.assigned_pilot_id = who.pilot_id
		assert_eq(ShipLaunch.pick_craft(b5, who).record, usual, title)
		assert_eq(_rows(b5, who)[0].id, usual.object_id, "and the list's first")


# Demotion ------------------------------------------------------------------------

func test_a_demoted_player_is_back_to_their_own_fighter() -> void:
	var who := _join(b5, Rank.CREWMAN)
	var id := who.pilot_id
	galaxy.merit.award(7, earthforce, 100)
	galaxy.merit.check()
	assert_eq(who.rank_name(), "Ensign")
	galaxy.merit.award(7, earthforce, 5)
	var shuttle := _stored(b5, SHUTTLE)[0]
	assert_eq(ShipLaunch.launch(b5, who, galaxy.ids, shuttle.object_id), "")
	var ship := galaxy.zones.character_by_pilot_id(id).current_ship
	ship.is_spawning = false
	ship.destroy()  # The only way down a rank: 105, less 5, less 1.
	await wait_process_frames(2)
	who = galaxy.zones.character_by_pilot_id(id)
	assert_eq(who.rank_name(), "Petty Officer")
	var base := who.current_ship
	assert_eq(AssignedFighter.ensure(base, who), "")
	var rows := _rows(base, who)
	assert_eq(rows.size(), 1)
	assert_true(rows[0].get("assigned", false))
	ShipStorage.number_stored([base] as Array[SpaceObject], galaxy.ids)
	for left in _stored(base, SHUTTLE):
		assert_eq(_picks(base, who, left), "not assigned to you")


# The scenario --------------------------------------------------------------------

func test_the_rank_must_be_on_a_militarys_ladder() -> void:
	for title: String in ["Earthforce", "Raiders"]:
		var scenario := (load(Content.path_of(&"b5:sandbox")) as Scenario).duplicate(true) as Scenario
		for f in scenario.factions:
			if f.name == title:
				f.any_craft_rank = "Admiral" if title == "Earthforce" else "Raider"
		assert_string_contains("; ".join(ScenarioLoader.validate(scenario, Content.registry)),
				"'%s': any craft from rank" % title)


func test_a_continued_world_has_the_rank_from_its_scenario() -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 5000, null, galaxy.saver.journal), OK)
	remove_child(galaxy)
	galaxy.free()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	store.close()
	var saved := galaxy.factions.find_by_name("Earthforce")
	assert_false(saved.takes_any_craft(Rank.PETTY_OFFICER))
	assert_true(saved.takes_any_craft(Rank.ENSIGN))
