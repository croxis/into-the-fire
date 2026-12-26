extends GutTest
## ObjectiveBoard: how orders pass from an issuer (a commander, NPC or player)
## to the characters below it. An objective is posted, with slots any eligible
## character may claim (filled once every slot is claimed), or assigned to one
## character. World data: the board lives in WorldState. Pilots are known by
## pilot ID, factions by faction ID, so the board needs no nodes.

var registry: FactionRegistry
var board: ObjectiveBoard
var b5: Faction
var aircrew: Faction
var narn: Faction

const COMMANDER := 1  # Pilot IDs.
const ALPHA_1 := 11
const ALPHA_2 := 12
const ALPHA_3 := 13
const NARN_PILOT := 21


func before_each() -> void:
	registry = FactionRegistry.new()
	var ea := registry.create("Earth Alliance")
	b5 = registry.create("Babylon 5", false, false, ea)
	aircrew = registry.create("Aircrew", true, false, b5)
	narn = registry.create("Narn Regime")
	board = ObjectiveBoard.new(WorldIds.new())


func _patrol(slots := 2) -> Objective:
	return board.post(Objective.Type.PATROL, COMMANDER, b5.faction_id, slots,
			{"route": [Vector3(1000, 0, 0), Vector3(0, 0, 1000)]}, "Patrol near Babylon 5")


func test_a_posting_is_open_to_its_side_and_the_factions_below_it() -> void:
	var patrol := _patrol()
	assert_eq(patrol.state, Objective.State.OPEN)
	assert_has(board.open_for(aircrew, registry), patrol, "a faction under Babylon 5")
	assert_has(board.open_for(b5, registry), patrol)
	assert_does_not_have(board.open_for(narn, registry), patrol, "another side")
	assert_does_not_have(board.open_for(registry.find_by_name("Earth Alliance"), registry), patrol,
			"not the side above the issuer's")


func test_a_carriers_air_group_may_claim_its_patrols_whatever_their_faction() -> void:
	# Owner, 2026-12-22: the Jovian stations' Earthforce pilots fly the station's
	# patrols, though Earthforce sits beside the Jovian Colonies, not below.
	var ea := registry.find_by_name("Earth Alliance")
	var colonies := registry.create("Jovian Colonies", true, false, ea)
	var earthforce := registry.create("Earthforce", true, false, ea)
	const STATION := 7
	var patrol := board.post(Objective.Type.PATROL, COMMANDER, colonies.faction_id, 3,
			{"route": [Vector3(1000, 0, 0)], "anchor_ship_id": STATION}, "Patrol near Europa")
	assert_does_not_have(board.open_for(earthforce, registry), patrol, "not their side's on its own")
	assert_has(board.open_for(earthforce, registry, STATION), patrol, "but their carrier's")
	assert_does_not_have(board.open_for(earthforce, registry, STATION + 1), patrol, "not another carrier's")
	assert_ne(board.claim(patrol.id, ALPHA_1, earthforce, registry), "", "checked: no carrier, no claim")
	assert_eq(board.claim(patrol.id, ALPHA_1, earthforce, registry, STATION), "")
	narn.relations[colonies.faction_id] = -10
	assert_ne(board.claim(patrol.id, NARN_PILOT, narn, registry, STATION), "",
			"never a side hostile to the poster's, even aboard")
	var dock := board.post(Objective.Type.DOCK, COMMANDER, colonies.faction_id, 1,
			{"carrier_id": STATION, "anchor_ship_id": STATION}, "Dock")
	assert_does_not_have(board.open_for(earthforce, registry, STATION), dock, "patrols and intercepts only")


func test_claims_fill_a_posting_and_releases_reopen_it() -> void:
	var patrol := _patrol(2)
	assert_eq(board.claim(patrol.id, ALPHA_1, aircrew, registry), "")
	assert_eq(patrol.state, Objective.State.OPEN, "one slot left")
	assert_eq(board.claim(patrol.id, ALPHA_2, aircrew, registry), "")
	assert_eq(patrol.state, Objective.State.FILLED)
	assert_does_not_have(board.open_for(aircrew, registry), patrol, "nothing left to claim")
	assert_ne(board.claim(patrol.id, ALPHA_3, aircrew, registry), "", "no slot for a third")
	board.release(patrol.id, ALPHA_1)
	assert_eq(patrol.state, Objective.State.OPEN, "a slot again")
	assert_eq(patrol.claims, [ALPHA_2])


func test_claims_are_checked() -> void:
	var patrol := _patrol()
	assert_ne(board.claim(patrol.id, NARN_PILOT, narn, registry), "", "not their side")
	assert_eq(board.claim(patrol.id, ALPHA_1, aircrew, registry), "")
	assert_ne(board.claim(patrol.id, ALPHA_1, aircrew, registry), "", "already claimed")
	assert_ne(board.claim(9999, ALPHA_1, aircrew, registry), "", "no such objective")


func test_an_assignment_is_for_its_assignee_only() -> void:
	var order := board.assign(Objective.Type.PATROL, COMMANDER, ALPHA_3, b5.faction_id,
			{"route": [Vector3.ZERO]}, "Fly this route")
	assert_eq(board.assigned_to(ALPHA_3), [order])
	assert_does_not_have(board.open_for(aircrew, registry), order, "not a posting")
	assert_ne(board.claim(order.id, ALPHA_1, aircrew, registry), "", "someone else")
	assert_eq(board.claim(order.id, ALPHA_3, aircrew, registry), "")
	assert_eq(order.state, Objective.State.FILLED)


func test_what_a_pilot_has_claimed() -> void:
	var first := _patrol(3)
	var second := _patrol(3)
	board.claim(first.id, ALPHA_1, aircrew, registry)
	board.claim(second.id, ALPHA_1, aircrew, registry)
	assert_eq(board.claimed_by(ALPHA_1), [first, second])
	board.release_all(ALPHA_1)  # E.g. the pilot died.
	assert_eq(board.claimed_by(ALPHA_1), [])


func test_completed_and_cancelled_objectives_take_no_claims() -> void:
	var done := _patrol()
	board.complete(done.id)
	assert_eq(done.state, Objective.State.COMPLETED)
	var dropped := _patrol()
	board.cancel(dropped.id)
	assert_eq(dropped.state, Objective.State.CANCELLED)
	for o in [done, dropped]:
		assert_ne(board.claim(o.id, ALPHA_1, aircrew, registry), "")
		assert_does_not_have(board.open_for(aircrew, registry), o)


func test_objectives_expire() -> void:
	var patrol := _patrol()
	patrol.expires_tick = 100
	board.expire(99)
	assert_eq(patrol.state, Objective.State.OPEN)
	board.expire(100)
	assert_eq(patrol.state, Objective.State.EXPIRED)


func test_closed_objectives_leave_the_board() -> void:
	# A long-running server would otherwise keep every order it ever gave.
	var kept := _patrol()
	var done := _patrol()
	var dropped := _patrol()
	var late := _patrol()
	late.expires_tick = 100
	watch_signals(board)
	board.complete(done.id)
	board.cancel(dropped.id)
	board.expire(100)
	assert_eq(board.size(), 1, "only the live one is held")
	assert_eq(board.get_objective(kept.id), kept)
	for o: Objective in [done, dropped, late]:
		assert_null(board.get_objective(o.id))
		assert_true(o.is_closed(), "whoever still holds it sees that it is over")
	assert_signal_emit_count(board, "changed", 3, "each closing is announced")
	board.cancel(done.id)  # Closing twice does nothing.
	assert_eq(done.state, Objective.State.COMPLETED)
	assert_ne(_patrol().id, late.id, "IDs are never reused")


func test_an_issuer_sees_what_it_issued() -> void:
	var patrol := _patrol()
	board.post(Objective.Type.PATROL, 2, b5.faction_id, 1, {}, "Someone else's")
	assert_eq(board.issued_by(COMMANDER), [patrol])


func test_changes_are_announced() -> void:
	# For what comes later: replication to players, the commander noticing a
	# posting filled, saves.
	watch_signals(board)
	var patrol := _patrol()
	assert_signal_emitted_with_parameters(board, "changed", [patrol])
	board.claim(patrol.id, ALPHA_1, aircrew, registry)
	assert_signal_emit_count(board, "changed", 2)


func test_ids_come_from_the_world() -> void:
	var ids := WorldIds.new()
	var a := ObjectiveBoard.new(ids)
	var b := ObjectiveBoard.new(ids)
	var first := a.post(Objective.Type.PATROL, COMMANDER, b5.faction_id, 1, {}, "")
	var second := b.post(Objective.Type.PATROL, COMMANDER, b5.faction_id, 1, {}, "")
	assert_ne(first.id, second.id, "never reused within a world")
	assert_eq(first.id, 1)


func test_the_world_state_holds_a_board() -> void:
	var state := WorldState.new()
	assert_not_null(state.objectives)
	var o := state.objectives.post(Objective.Type.PATROL, COMMANDER, 2, 1, {}, "")
	assert_eq(o.id, 1, "from the world's own IDs")


func test_a_new_id_counter_reaches_the_board() -> void:
	# WorldBuilder gives a new world a fresh WorldIds.
	var state := WorldState.new()
	state.ids = WorldIds.new()
	assert_eq(state.objectives.ids, state.ids)


# What a pilot has claimed is remembered between changes: NPCs ask every tick
# (2026-12-26).

## Compares claimed_by with a look through every objective on the board.
func _assert_claims_right(of: ObjectiveBoard, when: String) -> void:
	for pilot in [ALPHA_1, ALPHA_2, ALPHA_3, NARN_PILOT]:
		var held := of.all().filter(func(o: Objective) -> bool: return pilot in o.claims and not o.is_closed())
		assert_eq(of.claimed_by(pilot), held, "%s: pilot %d" % [when, pilot])


func test_what_a_pilot_has_claimed_is_right_after_every_change() -> void:
	_assert_claims_right(board, "empty")
	var first := _patrol(3)
	var second := _patrol(3)
	var third := _patrol(3)
	_assert_claims_right(board, "posted")
	board.claim(third.id, ALPHA_1, aircrew, registry)
	_assert_claims_right(board, "claimed")
	board.claim(first.id, ALPHA_1, aircrew, registry)
	board.claim(second.id, ALPHA_1, aircrew, registry)
	board.claim(second.id, ALPHA_2, aircrew, registry)
	assert_eq(board.claimed_by(ALPHA_1), [first, second, third], "oldest first, not as claimed")
	_assert_claims_right(board, "more claimed")
	board.release(first.id, ALPHA_1)
	_assert_claims_right(board, "released")
	board.set_slots(second.id, 5)
	board.set_params(second.id, {"seen": 1})
	_assert_claims_right(board, "changed")
	board.complete(second.id)
	_assert_claims_right(board, "completed")
	board.cancel(third.id)
	_assert_claims_right(board, "cancelled")
	first.expires_tick = 10
	board.claim(first.id, ALPHA_3, aircrew, registry)
	_assert_claims_right(board, "claimed again")
	board.expire(10)
	_assert_claims_right(board, "expired")
	assert_eq(board.size(), 0)


## Those told of a change ask who holds what at once.
func test_claims_are_right_as_a_change_is_told() -> void:
	board.changed.connect(func(o: Objective) -> void: _assert_claims_right(board, "told of %s" % o))
	var patrol := _patrol(2)
	board.claim(patrol.id, ALPHA_1, aircrew, registry)
	board.release(patrol.id, ALPHA_1)
	board.claim(patrol.id, ALPHA_2, aircrew, registry)
	board.complete(patrol.id)


func test_claims_are_right_on_a_loaded_board_and_a_clients_mirror() -> void:
	var patrol := _patrol(3)
	board.claim(patrol.id, ALPHA_1, aircrew, registry)
	var loaded := ObjectiveBoard.restored(WorldIds.new(), [Objective.from_data(patrol.to_data())])
	assert_eq(loaded.claimed_by(ALPHA_1).size(), 1)
	_assert_claims_right(loaded, "loaded")
	var mirror := ObjectiveBoard.new(WorldIds.new())
	_assert_claims_right(mirror, "empty")
	mirror.apply(patrol.to_data())
	assert_eq(mirror.claimed_by(ALPHA_1).size(), 1)
	_assert_claims_right(mirror, "sent")
	board.release(patrol.id, ALPHA_1)
	board.claim(patrol.id, ALPHA_2, aircrew, registry)
	mirror.apply(patrol.to_data())
	_assert_claims_right(mirror, "sent again")
	mirror.forget(patrol.id)
	_assert_claims_right(mirror, "forgotten")


func test_changing_the_list_you_were_given_changes_nothing_else() -> void:
	var patrol := _patrol(3)
	board.claim(patrol.id, ALPHA_1, aircrew, registry)
	board.claimed_by(ALPHA_1).clear()
	assert_eq(board.claimed_by(ALPHA_1), [patrol])
