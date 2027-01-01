extends GutTest
## The wing menu, the wheel's wing page and the list of wingmen, slice 5 (#114): what each player's client
## is told of a wing (WingRoster), and summoning, ordering and dismissing one by keys or by controller alone.
## The rules behind them: test_led_wings.gd.

const Build := preload("res://tests/unit/build.gd")
const LADDER := ["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander", "Commander", "Captain"]
const LIEUTENANT := 2

var galaxy: Galaxy
var system: System
var side: Faction
var base: Ship
var me: Character
var menu: WingMenu
var wheel: RadialMenu
var roster: WingRoster
var _was_player: int
var _saved_tick: int


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_was_player = LocalGameManager.player_id
	NetworkTime._tick = 100
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	system = Build.system(galaxy, "Here")
	side = galaxy.factions.create("Earthforce", true)
	side.ranks = PackedStringArray(LADDER)
	side.doctrine = FactionDoctrine.new()
	side.wing_rules = WingRules.new()
	side.wing_rules.pilots = {"Lieutenant": 3} as Dictionary[String, int]
	base = Build.station(galaxy, system, "Base", side)
	for i in 12:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = Build.STARFURY
		(base.get_component(ShipStorage) as ShipStorage).stored().append(r)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(side), 10_000, "test")
	for i in 3:
		_in_group(Build.npc(galaxy, base, "Pilot %d" % (i + 1), 1))
	me = _in_group(Build.player(galaxy, Build.starfury(galaxy, system, side, Vector3(0, 0, 5000)), "Anna", LIEUTENANT))
	LocalGameManager.player_id = me.get_player_id()
	menu = galaxy.hud.get_node("WingMenu")
	wheel = galaxy.hud.radial
	roster = galaxy.wing_roster
	galaxy.hud.help.progress.persist = false
	ControllerDefaults.apply({0: "Xbox"}, [])
	roster.update()


func after_each() -> void:
	NetworkTime._tick = _saved_tick
	LocalGameManager.player_id = _was_player
	InputMap.load_from_project_settings()


func _in_group(c: Character) -> Character:
	galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)
	return c


## A hostile fighter 2 km ahead of the player, whose ship sees it.
func _enemy() -> Ship:
	var raiders := galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(side, raiders, -30)
	var ship := Build.starfury(galaxy, system, raiders, Vector3(0, 0, 3000))
	ship.name = "Raider 1"
	me.current_ship.detected_ships.append(ship)
	return ship


func _summon() -> LedWing:
	galaxy.led_wings.summon(me)
	roster.update()
	return galaxy.led_wings.led_by(me.pilot_id)


## A player of [param faction], on no connection here, in a fighter.
func _other(who: String, faction: Faction, player_id := 77) -> Character:
	var ship := Build.starfury(galaxy, system, faction, Vector3(3000, 0, 5000))
	return ship.spawn_crew(Character.pilot_data(who, faction.faction_id, 1, galaxy.ids.next_pilot(), player_id, 0))


## [param pilot], aboard the base, is out in a fighter at [param at] now.
func _put_out(pilot: Character, at: Vector3) -> Character:
	var data := pilot.serialize()
	pilot.free()
	return Build.starfury(galaxy, system, side, at).spawn_crew(data)


func _pilot(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


func _key(code: Key, shift := false) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.shift_pressed = shift
	key.pressed = true
	menu._unhandled_input(key)


func _button(index: JoyButton) -> void:
	var press := InputEventJoypadButton.new()
	press.button_index = index
	press.pressed = true
	wheel._input(press)


## The wheel, held: LB, RB [param next] times, pointed at [param direction], let go.
func _wing_page(direction: Vector2, next := 0) -> void:
	wheel.open(0)
	_button(JOY_BUTTON_LEFT_SHOULDER)
	for i in next:
		_button(JOY_BUTTON_RIGHT_SHOULDER)
	wheel.point(direction, 0.01)
	wheel.release()


func _actions(options: Array[Dictionary]) -> Array:
	return options.map(func(o: Dictionary) -> String: return o.action)


# Keyboard ---------------------------------------------------------------------------

func test_by_keyboard_alone_a_wing_is_summoned_ordered_and_dismissed() -> void:
	_key(KEY_G)
	assert_true(menu.visible)
	_key(KEY_1)
	roster.update()
	assert_true(roster.leading)
	assert_eq(roster.members.size(), 3)
	assert_false(menu.visible, "an order closes it")
	_key(KEY_G)
	_key(KEY_1)
	assert_string_contains(me.current_ship.comms.reply, "forms up on you")
	_key(KEY_G)
	_key(KEY_6)
	roster.update()
	assert_false(roster.in_wing)


func test_g_again_goes_to_one_wingman_then_the_next_then_round() -> void:
	var w := _summon()
	_key(KEY_G)
	assert_eq(menu.who, 0, "all of it first")
	for id in w.members.duplicate():
		_key(KEY_G)
		assert_eq(menu.who, id)
	_key(KEY_G)
	assert_eq(menu.who, 0)
	_key(KEY_G)
	_key(KEY_G)
	var second: int = w.members[1]
	_key(KEY_6)
	assert_does_not_have(w.members, second, "only the second goes home")
	assert_eq(w.members.size(), 2)


func test_attacking_takes_a_hostile_target() -> void:
	var w := _summon()
	_key(KEY_G)
	_key(KEY_2)
	assert_true(menu.visible, "nothing was picked")
	galaxy.hud.targets.select(base)
	menu._process(0.1)
	_key(KEY_2)
	assert_true(menu.visible, "nor for a friend")
	var enemy := _enemy()
	galaxy.hud.targets.select(enemy)
	menu._process(0.1)
	_key(KEY_2)
	assert_false(menu.visible)
	assert_eq(w.order_of(w.members[0]), LedWings.Order.ATTACK)
	assert_eq(w.given_to(w.members[0]).target_id, enemy.ship_id)


## A neutral that shot the leader (#121), on a host. What a client hears of it: test_war_steps.gd.
func test_attacking_takes_a_neutral_that_shot_first() -> void:
	var w := _summon()
	var neutral := _enemy()
	galaxy.factions.clear_scores()
	galaxy.hud.targets.select(neutral)
	var texts := func() -> String: return WingOrders.options_for(roster, 0, me, neutral)[3].text
	assert_eq(WingOrders.options_for(roster, 0, me, neutral)[1].action, "")
	assert_eq(texts.call(), "Cover my target")
	var shot := Shot.new(Vector3.ZERO, Vector3.FORWARD, 0, 1.0, neutral)
	shot.side = neutral.faction
	me.current_ship.take_shot(1.0, shot)
	assert_eq(texts.call(), "Cover me")
	_key(KEY_G)
	menu._process(0.1)
	_key(KEY_2)
	assert_eq(w.given_to(w.members[0]).kind, LedWings.Order.ATTACK)
	assert_eq(w.given_to(w.members[0]).target_id, neutral.ship_id)


func test_cover_is_for_a_friend_selected_or_else_oneself() -> void:
	var w := _summon()
	var texts := func() -> String: return WingOrders.options_for(roster, 0, me, galaxy.hud.targets.target())[3].text
	assert_eq(texts.call(), "Cover me")
	galaxy.hud.targets.select(_enemy())
	assert_eq(texts.call(), "Cover me", "in a fight an enemy is selected")
	_key(KEY_G)
	_key(KEY_4)
	assert_eq(w.given_to(w.members[0]).kind, LedWings.Order.COVER)
	assert_eq(w.given_to(w.members[0]).target_id, 0)
	galaxy.hud.targets.select(base)
	assert_eq(texts.call(), "Cover my target")
	_key(KEY_G)
	_key(KEY_4)
	assert_eq(w.given_to(w.members[0]).target_id, base.ship_id)


func test_the_other_orders_by_key_and_by_wheel() -> void:
	var w := _summon()
	_key(KEY_G)
	_key(KEY_3)
	assert_eq(w.order_of(w.members[0]), LedWings.Order.ENGAGE_AT_WILL)
	_wing_page(Vector2(-1, 1))
	assert_eq(w.order_of(w.members[0]), LedWings.Order.HOLD_HERE)
	_wing_page(Vector2.DOWN, 2)
	assert_eq(w.order_of(w.members[1]), LedWings.Order.COVER, "the second alone")
	assert_eq(w.order_of(w.members[0]), LedWings.Order.HOLD_HERE)
	galaxy.hud.targets.select(_enemy())
	_wing_page(Vector2(1, -1))
	assert_eq(w.order_of(w.members[1]), LedWings.Order.ATTACK, "everybody again")


func test_keys_count_while_thrusting() -> void:
	# Shift is thrust.
	_key(KEY_G, true)
	assert_true(menu.visible)
	_key(KEY_1, true)
	assert_not_null(galaxy.led_wings.led_by(me.pilot_id))


func test_0_closes_it_and_comms_takes_its_place() -> void:
	_key(KEY_G)
	_key(KEY_0)
	assert_false(menu.visible)
	_key(KEY_G)
	var comms: CommsMenu = galaxy.hud.get_node("CommsMenu")
	comms.show_for(me, base)
	assert_false(menu.visible, "both would hear the number keys")
	_key(KEY_G)
	assert_false(comms.visible)


func test_a_wing_that_ends_closes_the_menu() -> void:
	# 1 was "form up" as they looked; now it would summon another wing.
	_summon()
	_key(KEY_G)
	galaxy.led_wings.give_order(me, LedWings.Order.RETURN_TO_BASE)
	roster.update()
	assert_false(menu.visible)


func test_an_order_for_a_wingman_who_just_left_goes_to_nobody() -> void:
	var w := _summon()
	_key(KEY_G)
	_key(KEY_G)
	galaxy.led_wings.give_order(me, LedWings.Order.RETURN_TO_BASE, w.members[0])
	roster.update()
	_key(KEY_6)
	assert_eq(w.members.size(), 2, "not the whole wing instead")
	assert_true(menu.visible)
	_key(KEY_G)
	assert_eq(menu.who, 0)


func test_the_number_keys_give_no_orders_behind_the_main_menu() -> void:
	_key(KEY_G)
	var main := Control.new()
	main.add_to_group(RadialMenu.MENU_GROUP)
	add_child_autofree(main)
	_key(KEY_1)
	assert_null(galaxy.led_wings.led_by(me.pilot_id), "nobody can see it")
	main.visible = false
	_key(KEY_1)
	assert_not_null(galaxy.led_wings.led_by(me.pilot_id), "back in the game it works on")


func test_the_number_keys_ask_for_nothing_with_no_character() -> void:
	_key(KEY_G)
	LocalGameManager.player_id = -1
	_key(KEY_1)
	assert_null(galaxy.led_wings.led_by(me.pilot_id))


func test_leaving_the_world_closes_it() -> void:
	_key(KEY_G)
	galaxy._clear_world()
	assert_false(menu.visible, "or it would be open in the next one")


func test_g_and_the_number_keys_do_nothing_else() -> void:
	for code: Key in [KEY_G, KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = true
		var used := InputMap.get_actions().filter(func(a: StringName) -> bool:
				return not a.begins_with("ui_") and key.is_action(a))
		assert_eq(used, [&"wing_menu"] if code == KEY_G else [], OS.get_keycode_string(code))


# Controller -------------------------------------------------------------------------

func test_by_controller_alone_a_wing_is_summoned_ordered_and_dismissed() -> void:
	_wing_page(Vector2.UP)
	roster.update()
	assert_eq(roster.members.size(), 3)
	_wing_page(Vector2.UP)
	assert_string_contains(me.current_ship.comms.reply, "forms up on you")
	_wing_page(Vector2(-1, -1))
	roster.update()
	assert_false(roster.in_wing)


func test_rb_picks_whom_the_order_is_for() -> void:
	var w := _summon()
	var second: int = w.members[1]
	_wing_page(Vector2(-1, -1), 2)
	assert_does_not_have(w.members, second)
	assert_eq(w.members.size(), 2)


func test_the_wheel_opens_on_comms_and_lb_goes_there_and_back() -> void:
	wheel.open(0)
	assert_eq(wheel.page, RadialMenu.Page.COMMS)
	_button(JOY_BUTTON_LEFT_SHOULDER)
	assert_eq(wheel.page, RadialMenu.Page.WING)
	assert_string_contains(wheel.captions()[1], "comms")
	_button(JOY_BUTTON_LEFT_SHOULDER)
	assert_eq(wheel.page, RadialMenu.Page.COMMS)
	_button(JOY_BUTTON_LEFT_SHOULDER)
	wheel.cancel()
	wheel.open(0)
	assert_eq(wheel.page, RadialMenu.Page.COMMS, "each time")


func test_on_the_comms_page_rb_is_still_the_next_target() -> void:
	wheel.open(0)
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_RIGHT_SHOULDER
	press.pressed = true
	assert_false(wheel.take(press))
	wheel.cancel()
	_button(JOY_BUTTON_LEFT_SHOULDER)
	assert_eq(wheel.page, RadialMenu.Page.COMMS, "closed, it hears nothing")


func test_the_wing_page_flips_no_switches() -> void:
	_summon()
	_wing_page(Vector2.DOWN)  # Autobreak on the other page.
	var inputs := InputSynchronizer.new()
	autofree(inputs)
	wheel.apply_to(inputs)
	assert_false(inputs.autobreak_toggle)


# What a client is told --------------------------------------------------------------

func test_nobody_outside_the_wing_is_told_of_it() -> void:
	_summon()
	var bystander := _other("Bea", side)
	assert_false(roster.roster_of(bystander).in_wing)
	assert_eq(roster.roster_of(bystander).members, [])
	assert_eq(roster.roster_of(bystander).needs, "Lieutenant")


func test_a_member_is_told_who_is_in_it_until_they_leave() -> void:
	_summon()
	var bea := _other("Bea", side)
	galaxy.led_wings.join(bea, "Anna")
	var told := roster.roster_of(bea)
	assert_true(told.in_wing)
	assert_false(told.leading)
	assert_eq(told.leader, [me.pilot_id, me.titled_name()])
	assert_eq(told.members.size(), 4)
	roster.receive(told)
	assert_eq(_actions(WingOrders.options_for(roster)), ["wing_leave"], "a member gives no orders")
	galaxy.led_wings.leave(bea)
	assert_false(roster.roster_of(bea).in_wing)


func test_it_says_names_and_orders_and_nothing_of_where_they_are() -> void:
	var w := _summon()
	var before := roster.roster_of(me)
	assert_eq(before.members[0], [w.members[0], _pilot(w.members[0]).titled_name(), LedWings.Order.FORM_UP, ""])
	var out := _put_out(_pilot(w.members[0]), Vector3(0, 0, 90_000))
	out.current_ship.health = 10
	assert_eq(roster.roster_of(me), before)


func test_a_player_told_to_go_home_shows_that_order() -> void:
	var w := _summon()
	var bea := _other("Bea", side)
	galaxy.led_wings.join(bea, "Anna")
	galaxy.led_wings.give_order(me, LedWings.Order.RETURN_TO_BASE, bea.pilot_id)
	assert_eq(w.order_of(bea.pilot_id), LedWings.Order.RETURN_TO_BASE)
	galaxy.led_wings.give_order(me, LedWings.Order.FORM_UP)
	assert_eq(w.order_of(bea.pilot_id), LedWings.Order.FORM_UP)


func test_it_outlasts_the_leaders_ship_and_a_new_connection() -> void:
	_summon()
	var data := me.serialize()
	me.current_ship.free()
	roster.update()
	assert_true(roster.in_wing, "between two ships")
	me = Build.starfury(galaxy, system, side, Vector3(0, 0, 7000)).spawn_crew(data)
	roster.update()
	assert_eq(roster.members.size(), 3)
	roster.receive(WingRoster.NOTHING.duplicate(true))  # A client that joins anew knows nothing,
	roster.multiplayer.peer_disconnected.emit(roster.multiplayer.get_unique_id())  # and its peer had left.
	roster.update()
	assert_eq(roster.members.size(), 3)


func test_the_next_world_knows_nothing_of_it() -> void:
	_summon()
	galaxy._forget_world_here()
	assert_false(roster.in_wing)


func test_too_low_a_rank_reads_what_it_takes() -> void:
	me.rank = 1
	roster.update()
	var options := WingOrders.options_for(roster)
	assert_eq(options[0].action, "")
	assert_string_contains(options[0].text, "Lieutenant")
	side.wing_rules = null
	roster.update()
	assert_eq(WingOrders.options_for(roster)[0].text, "Your side lends no wings")


# The list ---------------------------------------------------------------------------

func test_the_list_has_name_hull_order_and_distance() -> void:
	var w := _summon()
	var out := _put_out(_pilot(w.members[0]), Vector3(0, 0, 6500))
	out.current_ship.health = out.current_ship.max_health / 2
	var rows := WingList.rows_for(roster, me)
	assert_eq(rows.size(), 3)
	assert_eq(rows[0].name, out.titled_name())
	assert_eq(rows[0].place, "1.5 km")
	assert_almost_eq(float(rows[0].hull), 0.5, 0.02)
	assert_eq(rows[0].order, "Form up")
	assert_eq(rows[1].place, "aboard", "still in the hangar")
	assert_eq(rows[1].hull, -1.0, "not the station's hull")


func test_the_list_says_whom_an_order_is_about() -> void:
	var w := _summon()
	var enemy := _enemy()
	galaxy.led_wings.give_order(me, LedWings.Order.ATTACK, 0, enemy.ship_id)
	galaxy.led_wings.give_order(me, LedWings.Order.COVER, w.members[1])
	roster.update()
	var rows := WingList.rows_for(roster, me)
	assert_eq(rows[0].order, "Attack Raider 1")
	assert_eq(rows[1].order, "Cover you")
	assert_eq(WingOrders.short(roster.members[1], false), "Cover leader")
	me.current_ship.detected_ships.clear()
	roster.update()
	assert_eq(WingList.rows_for(roster, me)[0].order, "Attack a contact", "their side doesn't see it now")


func test_a_long_target_name_is_cut_short() -> void:
	var font := ThemeDB.fallback_font
	assert_eq(WingList.fitted("Hold", font, 130.0), "Hold")
	var cut := WingList.fitted("Attack Interplanetary Expeditions Shuttle 12", font, 130.0)
	assert_true(cut.begins_with("Attack ") and cut.ends_with("..."), cut)


func test_a_wingman_out_of_sight_is_no_contact() -> void:
	var w := _summon()
	var there := Build.system(galaxy, "There")
	var data := _pilot(w.members[0]).serialize()
	_pilot(w.members[0]).free()
	Build.starfury(galaxy, there, side).spawn_crew(data)
	var row := WingList.rows_for(roster, me)[0]
	assert_eq(row.place, "no contact")
	assert_eq(row.hull, -1.0)


func test_the_host_sees_no_more_in_hyperspace_than_their_side_does() -> void:
	# The host's machine has every ship (FogOfWar.marks).
	var w := _summon()
	var out := _put_out(_pilot(w.members[0]), Vector3(0, 0, 6500))
	system.leaves_ghosts = false
	galaxy.fog._host_picture = {}
	assert_eq(WingList.rows_for(roster, me)[0].place, "no contact")
	galaxy.fog._host_picture[out.current_ship] = true
	assert_eq(WingList.rows_for(roster, me)[0].place, "1.5 km")


func test_their_ships_are_marked_with_the_lists_numbers() -> void:
	var w := _summon()
	var out := _put_out(_pilot(w.members[1]), Vector3(0, 0, 6500))
	assert_eq(roster.mark_of(out.current_ship), "2")
	assert_eq(roster.mark_of(base), "", "the others are aboard: it isn't theirs")
	assert_eq(roster.mark_of(_other("Bea", side).current_ship), "")


func test_numbers_at_one_edge_dont_cover_each_other() -> void:
	var taken: Array[Vector2] = []
	for i in 9:
		var at := Vector2(100, 900)
		taken.append(at + ContactBrackets.edge_offset(at, Vector2.UP, taken))
	for i in 8:
		assert_gt(taken[i].distance_to(taken[i + 1]), 16.0)


func test_a_member_sees_the_leader_first() -> void:
	_summon()
	var bea := _other("Bea", side)
	galaxy.led_wings.join(bea, "Anna")
	roster.receive(roster.roster_of(bea))
	var rows := WingList.rows_for(roster, bea)
	assert_eq(rows[0].mark, "L")
	assert_eq(rows[0].name, me.titled_name())
	assert_eq(rows[-1].place, "you")
	assert_eq(roster.mark_of(me.current_ship), "L")


# Help -------------------------------------------------------------------------------

func test_help_shows_the_menu_to_those_who_may_lead() -> void:
	var help := galaxy.hud.help
	help.pad_layout = ControllerLayouts.XBOX
	help.update()
	assert_has(Array(help.lines()), "G: Wing: summon, give orders")
	help.device = 0
	help.update()
	assert_has(Array(help.lines()), "Y: Hold, then LB: wing orders")
	me.rank = 0
	roster.update()
	help.update()
	assert_does_not_have(Array(help.lines()), "Y: Hold, then LB: wing orders")
