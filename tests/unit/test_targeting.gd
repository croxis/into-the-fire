extends GutTest
## Deck control slice 3 (owner, 2026-11-30): T / R (Shift+T until 2026-12-03) select ships nearest
## first; C opens comms with the target (Request / Cancel docking for an
## own-side carrier); the pilot sees a status line and a marker on the cleared
## bay. No more clearing on entry: a bay takes only a ship that asked.

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction
var narn: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _ship(id: StringName, faction: Faction, at: Vector3) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = faction.faction_id
	s.place(Transform3D(Basis(), at))
	return s


## A player aboard [param ship]. Spawned as an NPC, then made a player: a
## player spawned straight onto a fighter wants its camera, which a test ship
## has none of.
func _pilot(ship: Ship) -> Character:
	var c := ship.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 1, galaxy.ids.next_pilot()))  # Peer 1: this machine.
	c._player_pilot_id = 5
	return c


func test_targets_go_nearest_first_and_round() -> void:
	var near := _ship(&"b5:aurora_starfury", aircrew, Vector3(100, 0, 0))
	var far := _ship(&"b5:aurora_starfury", aircrew, Vector3(900, 0, 0))
	var mid := _ship(&"b5:aurora_starfury", narn, Vector3(400, 0, 0))
	var list := TargetSelector.ordered([far, near, mid] as Array[SpaceObject], Vector3.ZERO)
	assert_eq(list, [near, mid, far] as Array[SpaceObject])
	assert_eq(TargetSelector.step(list, null, 1), near, "T with nothing selected: the nearest")
	assert_eq(TargetSelector.step(list, null, -1), far, "R: the farthest")
	assert_eq(TargetSelector.step(list, near, 1), mid)
	assert_eq(TargetSelector.step(list, far, 1), near, "round again")
	assert_eq(TargetSelector.step(list, near, -1), far)
	assert_null(TargetSelector.step([] as Array[SpaceObject], null, 1))


func test_the_hud_has_targeting_comms_and_status() -> void:
	var hud: HudLayer = galaxy.hud
	assert_not_null(hud.targets)
	assert_not_null(hud.get_node("CommsMenu"))
	assert_not_null(hud.get_node("DockStatusLabel"))
	for action in ["target_next", "target_prev", "target_subsystem", "priority_target", "comms"]:
		assert_true(InputMap.has_action(action), action)


func test_comms_offers_docking_with_an_own_side_carrier() -> void:
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var me := _pilot(fighter)
	var options := CommsMenu.options_for(me, hyperion)
	assert_eq(options.size(), 1)
	assert_eq(options[0].action, "request_docking")
	fighter.comms.dock_status = {"state": "waiting", "carrier": hyperion.ship_id, "ahead": 2}
	assert_eq(CommsMenu.options_for(me, hyperion)[0].action, "cancel_docking", "once asked")
	var narn_ship := _ship(&"b5:hyperion", narn, Vector3(-3000, 0, 0))
	assert_eq(CommsMenu.options_for(me, narn_ship)[0].action, "request_docking", "the Narn aren't hostile (Q6)")
	galaxy.factions.set_score(narn, ea, -30)
	assert_eq(CommsMenu.options_for(me, narn_ship)[0].action, "", "nothing to say to a hostile carrier")
	galaxy.factions.set_score(narn, ea, 0)
	assert_eq(CommsMenu.options_for(me, _ship(&"b5:aurora_starfury", aircrew, Vector3(50, 0, 0)))[0].action, "",
			"a fighter takes no ships")
	assert_eq(CommsMenu.options_for(me, null)[0].action, "")


func test_the_server_turns_away_requests_it_cannot_take() -> void:
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	assert_eq(DockingPolicy.request_refusal(hyperion, _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)), "")
	assert_eq(DockingPolicy.request_refusal(hyperion, _ship(&"b5:aurora_starfury", narn, Vector3.ZERO)), "",
			"another side, not hostile (Q6)")
	galaxy.factions.set_score(narn, ea, -30)
	assert_ne(DockingPolicy.request_refusal(hyperion, _ship(&"b5:aurora_starfury", narn, Vector3.ZERO)), "",
			"a hostile side")
	galaxy.factions.set_score(narn, ea, 0)
	assert_ne(DockingPolicy.request_refusal(hyperion, _ship(&"b5:hyperion", ea, Vector3(0, 0, 9000))), "",
			"too big")
	assert_ne(DockingPolicy.request_refusal(hyperion, hyperion), "")


func test_the_pilot_is_told_where_they_stand() -> void:
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	_pilot(fighter)
	assert_eq(hyperion.deck.status_of(fighter).state, "none")
	hyperion.deck.request_dock(fighter)
	hyperion.deck.update(10)
	var status := hyperion.deck.status_of(fighter)
	assert_eq(status.state, "cleared")
	assert_eq(status.carrier, hyperion.ship_id)
	assert_true(String(status.bay).begins_with("Spawner/Bay"))
	assert_eq(fighter.comms.dock_status, status, "sent to the pilot (here, as the host's own)")
	hyperion.deck.release(fighter)
	hyperion.deck.update(11)
	assert_eq(fighter.comms.dock_status.state, "none", "told once it is over")


func test_status_lines() -> void:
	assert_eq(DockStatusLabel.text_for({"state": "cleared", "bay": "Spawner/Bay2", "seconds": 112}, "EASS Hyperion"),
			"Cleared to dock at EASS Hyperion, Bay 2 (1:52 left)")
	assert_eq(DockStatusLabel.text_for({"state": "cleared", "bay": "rotation/Main Docking Bay", "seconds": 112}, "Babylon 5"),
			"Cleared to dock at Babylon 5, Main Docking Bay (1:52 left)")
	# "Number 2" meant nothing to a player (playtest 2026-12-27).
	for line: Array in [[0, "you're next"], [1, "1 ship ahead of you"], [2, "2 ships ahead of you"]]:
		assert_eq(DockStatusLabel.text_for({"state": "waiting", "ahead": line[0]}, "Babylon 5"),
				"Waiting for a free docking bay at Babylon 5: " + line[1])
	assert_eq(DockStatusLabel.text_for({"state": "denied", "seconds": 25}, "Babylon 5"),
			"Docking denied at Babylon 5: ask again in 25 s")
	assert_string_contains(DockStatusLabel.text_for({"state": "refused", "reason": "not on X's side"}, "X"), "refuses")
	assert_eq(DockStatusLabel.text_for({}, "X"), "")
	assert_eq(DockStatusLabel.text_for({"state": "none"}, "X"), "")


func test_the_cleared_bay_is_marked() -> void:
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	assert_eq(ContactBrackets.cleared_bay_position(galaxy, fighter), Vector3.INF, "nothing to mark")
	fighter.comms.dock_status = {"state": "cleared", "carrier": hyperion.ship_id, "bay": "Spawner/Bay2", "seconds": 60}
	var middle := (hyperion.get_node("Spawner/Bay2").get_child(0) as Node3D).global_position
	assert_almost_eq(ContactBrackets.cleared_bay_position(galaxy, fighter), middle, Vector3.ONE * 0.01)
	assert_eq(ContactBrackets.bay_text(fighter.comms.dock_status), "Dock here: Bay 2")


func test_a_ship_that_did_not_ask_is_refused_at_the_bay() -> void:
	# Until comms, a player's ship was cleared on entering a free bay; now it must ask.
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var bay: Area3D = hyperion.deck.lanes()[0]
	var fighter := _ship(&"b5:aurora_starfury", aircrew, (bay.get_child(0) as Node3D).global_position)
	_pilot(fighter)
	fighter.linear_velocity = hyperion.linear_velocity
	assert_eq(DockingPolicy.try_dock(hyperion, fighter, bay), "no clearance")
	assert_false(fighter.is_queued_for_deletion())


# Review fixes ----------------------------------------------------------------

func test_only_the_pilot_asks_for_their_ship() -> void:
	# A passenger or gunner aboard could ask the carrier to dock their ship.
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var pilot := _pilot(fighter)
	var cockpit := fighter.get_node("Consoles/Cockpit") as Console
	cockpit.vacate()
	assert_null(DockingPolicy.piloted_by(pilot), "aboard, but not at the helm")
	cockpit.occupy(pilot)
	assert_eq(DockingPolicy.piloted_by(pilot), fighter)
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var gunner := hyperion.spawn_crew(Character.pilot_data("Gunner", ea.faction_id, 1, galaxy.ids.next_pilot()))
	assert_null(DockingPolicy.piloted_by(gunner), "not a helm")


func test_a_refusal_fades_and_another_carriers_none_keeps_a_clearance() -> void:
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	fighter.comms._receive_dock_status({"state": "refused", "carrier": 3, "reason": "x"})
	assert_true(DockStatusLabel.shows(fighter, fighter.comms.dock_status_usec + 1000))
	assert_false(DockStatusLabel.shows(fighter, fighter.comms.dock_status_usec + DockStatusLabel.REFUSED_USEC + 1),
			"a refusal is said once, then goes")
	fighter.comms._receive_dock_status({"state": "cleared", "carrier": 2, "bay": "Spawner/Bay1", "seconds": 90})
	fighter.comms._receive_dock_status({"state": "none", "carrier": 3})
	assert_eq(fighter.comms.dock_status.state, "cleared", "carrier 3 having nothing doesn't end carrier 2's clearance")
	fighter.comms._receive_dock_status({"state": "none", "carrier": 2})
	assert_eq(fighter.comms.dock_status.state, "none")


func test_a_pilot_who_rejoins_is_told_their_docking_again() -> void:
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	_pilot(fighter)
	hyperion.deck.request_dock(fighter)
	hyperion.deck.update(10)
	assert_eq(fighter.comms.dock_status.state, "cleared")
	fighter.comms.dock_status = {}  # A rejoining client starts with none.
	DeckControl.resend_to(fighter, system)
	assert_eq(fighter.comms.dock_status.state, "cleared", "said again though nothing changed")


func test_comms_key_with_a_modifier_does_not_open_comms() -> void:
	var menu := galaxy.hud.get_node("CommsMenu") as CommsMenu
	var key := InputEventKey.new()
	key.keycode = KEY_C
	key.physical_keycode = KEY_C
	key.pressed = true
	key.shift_pressed = true
	menu._unhandled_input(key)
	assert_false(menu.visible, "Shift+C is not comms")


func test_comms_keys_do_nothing_behind_the_main_menu_or_without_a_character() -> void:
	var was_player := LocalGameManager.player_id
	var me := _pilot(_ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO))
	me._player_pilot_id = 5
	LocalGameManager.player_id = 5
	var hyperion := _ship(&"b5:hyperion", aircrew, Vector3(500, 0, 0))
	var menu := galaxy.hud.get_node("CommsMenu") as CommsMenu
	menu.option_chosen.disconnect(menu._send)
	var said := []
	menu.option_chosen.connect(func(action: String, _target: SpaceObject) -> void: said.append(action))
	var press := func(code: Key) -> void:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = true
		menu._unhandled_input(key)
	menu.show_for(me, hyperion)
	var main_menu := Control.new()
	main_menu.add_to_group(RadialMenu.MENU_GROUP)
	add_child_autofree(main_menu)
	press.call(KEY_1)
	assert_eq(said, [], "nobody can see it")
	press.call(KEY_C)
	assert_true(menu.visible, "nor closes it, or opens it, unseen")
	main_menu.hide()
	LocalGameManager.player_id = -1
	press.call(KEY_1)
	assert_eq(said, [], "nobody to say it")
	LocalGameManager.player_id = 5
	press.call(KEY_1)
	assert_eq(said, ["request_docking"], "back in the game it works on")
	LocalGameManager.player_id = was_player


func test_open_comms_follows_a_new_target() -> void:
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var narn_ship := _ship(&"b5:hyperion", narn, Vector3(-3000, 0, 0))
	galaxy.factions.set_score(narn, ea, -30)  # Hostile: no docking to offer (Q6).
	var me := _pilot(fighter)
	var hud: HudLayer = galaxy.hud
	var menu := hud.get_node("CommsMenu") as CommsMenu
	menu.show_for(me, hyperion)
	assert_eq(menu._options[0].action, "request_docking")
	hud.targets.select(narn_ship)
	assert_eq(menu.get_meta(&"target").get_ref(), narn_ship, "the menu is now for the new target")
	assert_eq(menu._options[0].action, "", "nothing to say to the Narn")
	hud.targets.select(hyperion)
	assert_eq(menu._options[0].action, "request_docking", "and back again")
	hud.targets.select(null)
	assert_false(menu.has_meta(&"target"), "no target: the menu says so")


func test_target_change_after_the_speaker_is_freed_closes_comms() -> void:
	# Regression: the player's character freed while comms was open (crash
	# 2026-12-27: "previously freed" in CommsMenu.show_for from _on_target_changed).
	var hyperion := _ship(&"b5:hyperion", ea, Vector3(2000, 0, 0))
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var narn_ship := _ship(&"b5:hyperion", narn, Vector3(-3000, 0, 0))
	var me := _pilot(fighter)
	var hud: HudLayer = galaxy.hud
	var menu := hud.get_node("CommsMenu") as CommsMenu
	menu.show_for(me, hyperion)
	me.free()
	hud.targets.select(narn_ship)
	assert_false(menu.visible, "the speaker is gone: comms closes instead of crashing")
