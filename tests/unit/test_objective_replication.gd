extends GutTest
## Players and objectives (slice 6): the server tells each player's client the
## objectives that concern it (open postings for its side, its own claims and
## assignments), as they change; the client keeps them in its own board, a
## mirror the HUD reads. Players accept and drop through RPCs, checked on the
## server like any claim; the pilot comes from the connection, never the call.

var galaxy: Galaxy
var system: System
var b5: Faction
var aircrew: Faction
var narn: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	aircrew = galaxy.factions.create("Aircrew", true, false, b5)
	narn = galaxy.factions.create("Narn Regime", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _carrier() -> Ship:
	var hyperion: Ship = Content.instantiate(&"b5:hyperion")
	hyperion.ship_id = galaxy.ids.next_ship()
	system.add_ship(hyperion)
	hyperion.faction_id = b5.faction_id
	return hyperion


## A logged-in player on peer [param peer] with a character aboard [param ship], their home.
func _player(ship: Ship, player_name: String, faction: Faction, peer: int) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", peer)
	var player: Player = players.find_player_by_netid(peer)
	# The spawner itself: spawn_crew would send camera RPCs to a peer that isn't there.
	var data := Character.pilot_data(player_name, faction.faction_id, peer, galaxy.ids.next_pilot(), player.player_id)
	data["wing_carrier_id"] = ship.ship_id
	return ship.get_node("CrewMultiplayerSpawner").spawn(data)


func _patrol(anchor: Ship) -> Objective:
	return CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, 99, anchor, 3, 20000.0)


func test_an_objective_survives_the_trip_as_plain_data() -> void:
	var patrol := _patrol(_carrier())
	patrol.claims.append(42)
	var data := patrol.to_data()
	for key in data:
		assert_false(data[key] is Object, "%s is plain data" % key)
	var copy := Objective.from_data(data)
	assert_eq(copy.to_data(), data)
	assert_eq(copy.claims, [42])
	assert_eq(copy.params.route, patrol.params.route)


func test_a_mirror_takes_and_forgets_objectives() -> void:
	var patrol := _patrol(_carrier())
	var mirror := ObjectiveBoard.new(WorldIds.new())
	mirror.apply(patrol.to_data())
	assert_eq(mirror.get_objective(patrol.id).description, patrol.description)
	patrol.claims.append(7)
	mirror.apply(patrol.to_data())
	assert_eq(mirror.get_objective(patrol.id).claims, [7], "updated in place")
	assert_eq(mirror.size(), 1)
	mirror.forget(patrol.id)
	assert_null(mirror.get_objective(patrol.id))


func test_what_concerns_a_player() -> void:
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var me := _player(carrier, "Ivanova", aircrew, 5)
	var narn_player := _player(carrier, "GKar", narn, 6)
	narn_player.wing_carrier_id = 0
	var order := galaxy.state.objectives.assign(Objective.Type.PATROL, 99, me.pilot_id, b5.faction_id, {}, "Just you")
	var mine := galaxy.replicator.relevant_for(me)
	assert_has(mine, patrol, "open for my side")
	assert_has(mine, order, "assigned to me")
	assert_does_not_have(galaxy.replicator.relevant_for(narn_player), patrol, "not their side")
	galaxy.state.objectives.claim(patrol.id, 77, aircrew, galaxy.factions)
	galaxy.state.objectives.claim(patrol.id, 78, aircrew, galaxy.factions)
	galaxy.state.objectives.claim(patrol.id, me.pilot_id, aircrew, galaxy.factions)
	assert_has(galaxy.replicator.relevant_for(me), patrol, "filled, but mine")


func test_a_player_claims_through_their_connection() -> void:
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var me := _player(carrier, "Ivanova", aircrew, 5)
	assert_eq(galaxy.replicator.claim_for_peer(5, patrol.id), "")
	assert_has(patrol.claims, me.pilot_id, "their own pilot, from the peer")
	assert_ne(galaxy.replicator.claim_for_peer(5, patrol.id), "", "already claimed")
	assert_ne(galaxy.replicator.claim_for_peer(9, patrol.id), "", "a peer with no player")
	galaxy.replicator.release_for_peer(5, patrol.id)
	assert_does_not_have(patrol.claims, me.pilot_id)


func test_another_side_cannot_claim() -> void:
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	_player(carrier, "GKar", narn, 6).wing_carrier_id = 0
	assert_eq(galaxy.replicator.claim_for_peer(6, patrol.id), "not for that side")


func test_changes_are_sent_once_and_withdrawals_forgotten() -> void:
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var me := _player(carrier, "Ivanova", aircrew, 5)
	var sent := galaxy.replicator.objective_updates_for(5, me)
	assert_eq(sent.send.map(func(d: Dictionary) -> int: return d.id), [patrol.id], "new: sent")
	assert_eq(sent.forget, [])
	assert_eq(galaxy.replicator.objective_updates_for(5, me).send, [], "unchanged: not again")
	galaxy.state.objectives.claim(patrol.id, 77, aircrew, galaxy.factions)
	assert_eq(galaxy.replicator.objective_updates_for(5, me).send.size(), 1, "changed: again")
	galaxy.state.objectives.cancel(patrol.id)
	assert_eq(galaxy.replicator.objective_updates_for(5, me).forget, [patrol.id], "over: forgotten")


func test_the_hud_lists_postings_and_accepts() -> void:
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var me := _player(carrier, "Ivanova", aircrew, 5)
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	var requested := []
	panel.accept_requested.connect(func(id: int) -> void: requested.append(id))
	panel.refresh(galaxy.state.objectives, me, galaxy.factions)
	var accept := panel.find_child("Accept%d" % patrol.id, true, false) as Button
	assert_not_null(accept, "an Accept button for the posting")
	accept.pressed.emit()
	assert_eq(requested, [patrol.id])
	galaxy.state.objectives.claim(patrol.id, me.pilot_id, aircrew, galaxy.factions)
	panel.refresh(galaxy.state.objectives, me, galaxy.factions)
	assert_not_null(panel.find_child("Drop%d" % patrol.id, true, false), "now mine: Drop")
	assert_null(panel.find_child("Accept%d" % patrol.id, true, false))


func test_accept_can_be_clicked_with_the_passenger_hud_up() -> void:
	# Playtest 2026-11-27: Accept did nothing aboard Babylon 5. The panel was
	# placed off the left of the screen, and the passenger HUD, a container
	# spanning the top of the screen above the panel, kept the clicks there.
	# (A click can't be simulated here: GUT's own window is above the game's.)
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var me := _player(carrier, "Ivanova", aircrew, 5)
	var hud := galaxy.hud
	hud.show_passenger(carrier, func() -> void: pass)
	var panel := hud.get_node("ObjectivesPanel") as ObjectivesPanel
	panel.refresh(galaxy.state.objectives, me, galaxy.factions)
	await wait_process_frames(2)  # Laid out.
	var screen := get_viewport().get_visible_rect()
	assert_true(screen.encloses(panel.get_global_rect()), "the panel is on screen")
	assert_gt(panel.get_global_rect().position.x, screen.size.x / 2.0, "on the right")
	var accept := panel.find_child("Accept%d" % patrol.id, true, false) as Button
	var blocking := []
	for node in hud.find_children("*", "Control", true, false):
		var c := node as Control
		if c == panel or panel.is_ancestor_of(c) or not c.is_visible_in_tree():
			continue
		if c.mouse_filter != Control.MOUSE_FILTER_IGNORE and c.get_global_rect().intersects(accept.get_global_rect()):
			blocking.append(c.name)
	assert_eq(blocking, [], "nothing else on the HUD takes the mouse over Accept")


func test_the_panel_shows_goods_contracts_beside_the_players_own_objective() -> void:
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var me := _player(carrier, "Ivanova", aircrew, 5)
	var fund := galaxy.state.economy.ledger.account(Account.Owner.STATION, 9, Account.FUND_OPERATING)
	galaxy.state.economy.ledger.mint(fund, 1000, "test")
	var contract := galaxy.state.objectives.post_delivery(0, b5.faction_id, 9, &"b5:water", 200, 3, fund,
			"Deliver Water to Babylon 5", 9000)
	contract.delivered = 40
	galaxy.state.objectives.claim(patrol.id, me.pilot_id, aircrew, galaxy.factions)
	assert_has(galaxy.replicator.relevant_for(me), contract, "sent, though they hold an objective")
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(galaxy.state.objectives, me, galaxy.factions)
	var texts := panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	assert_has(texts, "Deliver Water to Babylon 5 (40/200), +3 cr each")
	assert_null(panel.find_child("Accept%d" % contract.id, true, false), "nobody claims one")


func test_a_players_reward_reaches_their_wallet() -> void:
	var carrier := _carrier()
	var me := _player(carrier, "Ivanova", aircrew, 5)
	var economy := galaxy.state.economy
	economy.ledger.mint(economy.treasury(b5), 500, "test")
	var job := galaxy.state.objectives.post_rewarded(Objective.Type.DESTROY, 0, b5.faction_id, 1, {}, "Raiders",
			economy.treasury(b5), 200)
	assert_eq(galaxy.replicator.claim_for_peer(5, job.id), "")
	galaxy.state.objectives.complete(job.id)
	assert_eq(economy.wallet_of(me).balance, 200)
