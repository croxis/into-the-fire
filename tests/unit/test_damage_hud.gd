extends GutTest
## The pilot's own damage on the HUD (#91): DamagePanel lists the damaged systems of the
## ship the local player flies, DamageNotice says when one is newly hit or lost.

const MAIN := "Engines/Thruster5"  # Top left main engine.
const OTHER := "Engines/Thruster8"  # Bottom right main engine.

var galaxy: Galaxy
var system: System
var aircrew: Faction
var fighter: Ship
var pilot: Character
var panel: DamagePanel
var notice: DamageNotice
var _was_player: int


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	aircrew = galaxy.factions.create("Aircrew", true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	fighter = _ship()
	pilot = fighter.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 5
	LocalGameManager.player_id = 5
	(fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	panel = galaxy.hud.get_node("DamagePanel")
	notice = galaxy.hud.get_node("DamageNotice")


func after_each() -> void:
	LocalGameManager.player_id = _was_player


func _ship() -> Ship:
	var s: Ship = Content.instantiate(&"b5:aurora_starfury")
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = aircrew.faction_id
	return s


func _wear(path: String, share: float, ship := fighter) -> void:
	var h := SystemHealth.of(ship.get_node(path))
	h.points = h.max_points * share


# --- The list ---

func test_nothing_shows_while_nothing_is_damaged() -> void:
	panel.update()
	assert_false(panel.visible)


func test_a_damaged_engine_is_listed_with_how_much_of_it_is_left() -> void:
	_wear(MAIN, 0.6)
	panel.update()
	assert_true(panel.visible)
	assert_eq(Array(panel.lines()), ["Top left main engine 60%"])


func test_a_lost_one_says_so_in_words_and_comes_first() -> void:
	_wear(MAIN, 0.6)
	_wear(OTHER, 0.0)
	panel.update()
	assert_eq(Array(panel.lines()), ["Bottom right main engine LOST", "Top left main engine 60%"], "worst first")


func test_barely_scratched_is_not_shown_as_whole_nor_barely_working_as_nothing() -> void:
	_wear(MAIN, 0.999)
	_wear(OTHER, 0.001)
	panel.update()
	assert_eq(Array(panel.lines()), ["Bottom right main engine 1%", "Top left main engine 99%"])


func test_repaired_it_goes_away() -> void:
	_wear(MAIN, 0.6)
	panel.update()
	_wear(MAIN, 1.0)
	panel.update()
	assert_false(panel.visible)


func test_a_long_list_shows_the_worst_and_counts_the_rest() -> void:
	for t in fighter.get_node("Engines").get_children():
		_wear("Engines/" + t.name, 0.5)
	_wear(MAIN, 0.1)
	panel.update()
	var lines := panel.lines()
	assert_eq(lines.size(), DamagePanel.MAX_ROWS + 1)
	assert_eq(lines[0], "Top left main engine 10%")
	assert_eq(lines[-1], "and %d more" % (16 - DamagePanel.MAX_ROWS))


func test_only_the_one_who_flies_it_sees_it() -> void:
	_wear(MAIN, 0.6)
	(fighter.get_node("Consoles/Cockpit") as Console).vacate(pilot)
	panel.update()
	assert_false(panel.visible, "aboard, but not at the helm")
	LocalGameManager.player_id = -1
	panel.update()
	assert_false(panel.visible, "nobody")


func test_another_ships_damage_is_not_shown() -> void:
	_wear(MAIN, 0.2, _ship())
	panel.update()
	assert_false(panel.visible)


func test_a_remote_pilot_sees_what_the_server_synced() -> void:
	# On a client nothing calls damage(): the synchronizer sets system_points.
	var points := fighter.system_points
	points[fighter.system_healths.find(SystemHealth.of(fighter.get_node(MAIN)))] = 0.0
	notice.update(0)
	fighter.system_points = points
	panel.update()
	notice.update(100)
	assert_eq(Array(panel.lines()), ["Top left main engine LOST"])
	assert_eq(notice.text, "Top left main engine lost")


# --- The notice (times in milliseconds) ---

func test_a_new_hit_is_announced_then_goes() -> void:
	notice.update(0)
	assert_false(notice.visible)
	_wear(MAIN, 0.6)
	notice.update(100)
	assert_true(notice.visible)
	assert_eq(notice.text, "Top left main engine hit")
	notice.update(100 + DamageNotice.SHOW_MSEC)
	assert_false(notice.visible)


func test_sustained_fire_is_one_notice_until_it_is_lost() -> void:
	notice.update(0)
	var shown := 0
	var was := false
	for i in 90:  # A hit every 0.2 s for 18 s, never destroying it.
		_wear(MAIN, 0.95 - i * 0.01)
		notice.update(100 + i * 200)
		if notice.visible and not was:
			shown += 1
		was = notice.visible
	assert_eq(shown, 1)
	_wear(MAIN, 0.0)
	notice.update(20000)
	assert_true(notice.visible)
	assert_eq(notice.text, "Top left main engine lost")


func test_hit_again_after_a_quiet_spell_is_news() -> void:
	notice.update(0)
	_wear(MAIN, 0.8)
	notice.update(100)
	_wear(MAIN, 0.6)
	notice.update(200 + DamageNotice.QUIET_MSEC)
	assert_true(notice.visible)
	assert_eq(notice.text, "Top left main engine hit")


func test_a_burst_across_engines_does_not_flicker_through_them() -> void:
	notice.update(0)
	_wear(MAIN, 0.8)
	notice.update(100)
	_wear(OTHER, 0.8)
	notice.update(300)
	assert_eq(notice.text, "Top left main engine hit", "the list shows the other")


func test_a_loss_replaces_a_hit_and_a_hit_never_replaces_a_loss() -> void:
	notice.update(0)
	_wear(MAIN, 0.8)
	notice.update(100)
	_wear(OTHER, 0.0)
	notice.update(200)
	assert_eq(notice.text, "Bottom right main engine lost")
	_wear("Guns/Gun4", 0.5)
	notice.update(300)
	assert_eq(notice.text, "Bottom right main engine lost")


func test_two_lost_at_once_are_both_named() -> void:
	notice.update(0)
	_wear(MAIN, 0.0)
	_wear("Guns/Gun4", 0.0)
	notice.update(100)
	assert_string_contains(notice.text, "Top left main engine lost")
	assert_string_contains(notice.text, "Top left gun lost")


func test_a_second_loss_does_not_hide_the_first() -> void:
	notice.update(0)
	_wear(MAIN, 0.0)
	notice.update(100)
	_wear(OTHER, 0.0)
	notice.update(200)
	assert_eq(notice.text, "Top left main engine lost\nBottom right main engine lost")
	notice.update(200 + DamageNotice.SHOW_MSEC)
	assert_false(notice.visible)
	_wear("Guns/Gun4", 0.0)
	notice.update(300 + DamageNotice.SHOW_MSEC)
	assert_eq(notice.text, "Top left gun lost", "the others were shown")


func test_many_losses_name_the_latest_few() -> void:
	notice.update(0)
	for t in fighter.get_node("Engines").get_children():
		_wear("Engines/" + t.name, 0.0)
	notice.update(100)
	assert_eq(notice.text.split("\n").size(), DamageNotice.MAX_LOSSES)


func test_a_first_hit_kept_quiet_is_told_once_there_is_room() -> void:
	notice.update(0)
	_wear(MAIN, 0.8)
	notice.update(100)
	_wear(OTHER, 0.8)
	notice.update(200)  # The first notice still shows.
	_wear(OTHER, 0.7)
	notice.update(200 + DamageNotice.SHOW_MSEC)
	assert_true(notice.visible)
	assert_eq(notice.text, "Bottom right main engine hit")


func test_every_ships_names_fit_beside_the_bar() -> void:
	var font := panel.get_theme_default_font()
	for id: StringName in [&"b5:aurora_starfury", &"b5:raider_fighter", &"b5:hyperion", &"b5:ea_shuttle_cargo",
			&"b5:ea_freighter_medium", &"b5:raider_carrier"]:
		var ship: Ship = Content.instantiate(id)
		ship.ship_id = galaxy.ids.next_ship()
		system.add_ship(ship)
		for part in ShipPart.all_of(ship):
			var width := font.get_string_size(part.name, HORIZONTAL_ALIGNMENT_LEFT, -1, DamagePanel.FONT_SIZE).x
			assert_lte(width, DamagePanel.NAME_WIDTH, "%s: %s" % [id, part.name])


func test_old_damage_is_no_news_in_a_ship_just_taken() -> void:
	# A damaged fighter launched from the hangar, or the new copy of one that jumped.
	_wear(MAIN, 0.4)
	notice.update(0)
	assert_false(notice.visible)
	_wear(MAIN, 0.2)
	notice.update(100)
	assert_true(notice.visible, "but another hit is")


func test_a_repair_is_no_hit() -> void:
	_wear(MAIN, 0.4)
	notice.update(0)
	_wear(MAIN, 1.0)
	notice.update(100)
	assert_false(notice.visible)


func test_the_notice_goes_with_the_ship() -> void:
	notice.update(0)
	_wear(MAIN, 0.0)
	notice.update(100)
	LocalGameManager.player_id = -1
	notice.update(200)
	assert_false(notice.visible)


func test_they_stay_on_screen_and_let_clicks_through() -> void:
	var screen := SubViewport.new()
	screen.size = Vector2i(1280, 720)
	add_child_autofree(screen)
	var hud := HudLayer.new()
	screen.add_child(hud)
	await wait_process_frames(2)
	for control: Control in [hud.get_node("DamagePanel"), hud.get_node("DamageNotice")]:
		assert_true(Rect2(0, 0, 1280, 720).encloses(control.get_global_rect()), "%s at %s" % [control.name, control.get_global_rect()])
		assert_eq(control.mouse_filter, Control.MOUSE_FILTER_IGNORE)
