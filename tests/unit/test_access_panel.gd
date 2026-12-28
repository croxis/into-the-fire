extends GutTest
## The HUD's Access section (AccessPanel, economy slice 7a, #35): who is
## captain, and for the captain the access mode, the crew list and Make
## captain; for the faction's leader only Make captain. Built from the view
## the server sends (ShipCaptain.view). Structural: GUT's window blocks
## simulated clicks, so the requests are checked through the signals.

var galaxy: Galaxy
var ea: Faction
var narn: Faction
var ship: Ship
var panel: AccessPanel


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander", "Commander"])
	narn = galaxy.factions.create("Narn Regime")
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	panel = AccessPanel.new()
	add_child_autofree(panel)


func _crew(crew_name: String, rank: int, faction: Faction = null) -> Character:
	var f := faction if faction else ea
	return ship.spawn_crew(Character.pilot_data(crew_name, f.faction_id, 0, galaxy.ids.next_pilot(), 0, rank))


func _labels() -> Array:
	return panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)


func test_nothing_without_a_view() -> void:
	var me := _crew("Ann", 4)
	panel.refresh(me)
	assert_false(panel.visible)


func test_everyone_sees_who_is_captain_and_the_access() -> void:
	var captain := _crew("Ann", 4)
	var me := _crew("Bob", 0)
	ShipCaptain.set_access(ship, captain, ShipOwnership.Access.RANK, 2)
	ship.crew.access_view = ShipCaptain.view(ship)
	panel.refresh(me)
	assert_true(panel.visible)
	assert_eq(_labels()[0], "Captain: Ann  -  Lieutenant or higher")
	assert_eq(panel.find_children("*", "OptionButton", true, false).size(), 0, "only the captain changes it")
	assert_eq(panel.find_children("*", "Button", true, false).size(), 0, "nor names a captain")


func test_the_captain_gets_the_mode_and_the_people_aboard() -> void:
	var me := _crew("Ann", 4)
	var bob := _crew("Bob", 0)
	_crew("G'Kar", 0, narn)
	ShipCaptain.captain_of(ship)
	ShipCaptain.set_crew(ship, me, bob.pilot_id, true)
	ship.crew.access_view = ShipCaptain.view(ship)
	assert_eq(AccessPanel.people_of(ship, me, ship.crew.access_view),
			[{"pilot_id": bob.pilot_id, "player_id": 0, "name": "Bob", "on_list": true, "aboard": true}], "the side, but me")
	panel.refresh(me)
	assert_eq(panel.find_children("*", "OptionButton", true, false).size(), 2, "mode and rank")
	var boxes := panel.find_children("*", "CheckBox", true, false)
	assert_eq(boxes.size(), 1)
	assert_true((boxes[0] as CheckBox).button_pressed, "Bob is on the crew list")

	watch_signals(panel)
	(boxes[0] as CheckBox).button_pressed = false
	assert_signal_emitted_with_parameters(panel, "crew_requested", [ship, bob.pilot_id, false, false])
	var make: Button = panel.find_children("*", "Button", true, false).filter(
			func(b: Button) -> bool: return b.text == "Make captain")[0]
	make.pressed.emit()
	assert_signal_emitted_with_parameters(panel, "captain_requested", [ship, bob.pilot_id])
	var mode: OptionButton = panel.find_children("*", "OptionButton", true, false)[0]
	mode.item_selected.emit(ShipOwnership.Access.CREW_LIST)
	assert_signal_emitted_with_parameters(panel, "access_requested", [ship, ShipOwnership.Access.CREW_LIST, 0])


func test_someone_on_the_list_but_away_shows_but_cannot_be_captain() -> void:
	var me := _crew("Ann", 4)
	ShipCaptain.captain_of(ship)
	ship.ownership.allowed = PackedInt64Array([999])
	ship.crew.access_view = ShipCaptain.view(ship)
	var people := AccessPanel.people_of(ship, me, ship.crew.access_view)
	assert_eq(people, [{"pilot_id": 999, "player_id": 0, "name": "pilot 999 (away)", "on_list": true, "aboard": false}])


func test_an_away_player_comes_off_the_list_by_player_id() -> void:
	var me := _crew("Ann", 4)
	ShipCaptain.captain_of(ship)
	ship.ownership.allowed_players = PackedInt64Array([77])
	ship.crew.access_view = ShipCaptain.view(ship)
	var people := AccessPanel.people_of(ship, me, ship.crew.access_view)
	assert_eq(people, [{"pilot_id": 0, "player_id": 77, "name": "player 77 (away)", "on_list": true,
			"aboard": false}])
	panel.refresh(me)
	watch_signals(panel)
	(panel.find_children("*", "CheckBox", true, false)[0] as CheckBox).button_pressed = false
	assert_signal_emitted_with_parameters(panel, "crew_requested", [ship, 77, false, true])


func test_the_leader_may_only_name_a_captain() -> void:
	_crew("Ann", 4)
	var me := _crew("Bob", 0)
	ea.leader_id = me.pilot_id
	ShipCaptain.captain_of(ship)
	ship.crew.access_view = ShipCaptain.view(ship, me)
	panel.refresh(me)
	assert_eq(panel.find_children("*", "OptionButton", true, false).size(), 0)
	var make := panel.find_children("*", "Button", true, false).filter(
			func(b: Button) -> bool: return b.text == "Make captain")
	assert_eq(make.size(), 2, "for Ann, and for the leader themselves")
