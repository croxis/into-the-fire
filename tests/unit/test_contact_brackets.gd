extends GutTest
## ContactBrackets: every ship the player's client knows in the viewed zone
## gets a bracket on the HUD that stays visible however far away it is (a
## Starfury 10 km out is less than a pixel), with its name and distance; one
## off screen gets an arrow at the edge pointing to it. Fog of war already
## decides which ships a client knows.

const SIZE := Vector2(1600, 900)

var viewport: SubViewport
var camera: Camera3D


func before_each() -> void:
	viewport = SubViewport.new()
	viewport.size = SIZE
	add_child_autofree(viewport)
	camera = Camera3D.new()
	viewport.add_child(camera)
	camera.current = true  # At the origin, looking down -Z.


func test_a_ship_ahead_is_bracketed_where_it_is() -> void:
	var mark := ContactBrackets.place(camera, Vector3(0, 0, -10000), SIZE)
	assert_true(mark.on_screen)
	assert_almost_eq(mark.position, SIZE / 2.0, Vector2.ONE * 1.0, "dead ahead: the middle")


func test_an_edge_arrow_points_its_way() -> void:
	var at := Vector2(100, 100)
	var points := ContactBrackets.arrow_points(at, 0.0)
	assert_eq(points.size(), 3)
	assert_almost_eq(points[0], at + Vector2(12, 0), Vector2.ONE * 0.001, "the tip, along the angle")
	assert_lt(points[1].x, at.x)
	assert_lt(points[2].x, at.x)


func test_a_ship_behind_points_from_the_edge() -> void:
	var mark := ContactBrackets.place(camera, Vector3(0, 0, 10000), SIZE)
	assert_false(mark.on_screen, "behind the camera is never on screen")
	var right := ContactBrackets.place(camera, Vector3(5000, 0, 5000), SIZE)
	assert_false(right.on_screen)
	assert_almost_eq(right.position.x, SIZE.x - ContactBrackets.EDGE_MARGIN, 1.0, "behind and to the right: the right edge")
	assert_gt(cos(right.angle), 0.9, "pointing right")


func test_an_edge_arrow_stays_inside_the_screen() -> void:
	for p in [Vector3(-90000, 3000, -100), Vector3(0, 80000, -10), Vector3(100, -100, 9000)]:
		var mark := ContactBrackets.place(camera, p, SIZE)
		assert_between(mark.position.x, ContactBrackets.EDGE_MARGIN - 0.5, SIZE.x - ContactBrackets.EDGE_MARGIN + 0.5, str(p))
		assert_between(mark.position.y, ContactBrackets.EDGE_MARGIN - 0.5, SIZE.y - ContactBrackets.EDGE_MARGIN + 0.5, str(p))


func test_distance_reads_in_metres_then_kilometres() -> void:
	assert_eq(ContactBrackets.distance_text(850.0), "850 m")
	assert_eq(ContactBrackets.distance_text(12345.0), "12.3 km")
	assert_eq(ContactBrackets.distance_text(250000.0), "250 km")


func _world() -> Dictionary:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	var b5 := galaxy.factions.create("Babylon 5", false, false, ea)
	var aircrew := galaxy.factions.create("Aircrew", true, false, b5)
	var narn := galaxy.factions.create("Narn Regime")
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	return {"galaxy": galaxy, "system": system, "ea": ea, "b5": b5, "aircrew": aircrew,
		"narn": narn}


func _ship(w: Dictionary, faction: Faction, pilot := "") -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	(w.system as System).add_ship(ship)
	ship.faction_id = faction.faction_id
	if pilot:
		ship.spawn_crew(Character.pilot_data(pilot, faction.faction_id, 0, (w.galaxy as Galaxy).ids.next_pilot()))
	return ship


func test_sides_by_top_level_faction() -> void:
	var w := _world()
	var mine := _ship(w, w.aircrew)
	assert_eq(ContactBrackets.side_of(_ship(w, w.ea), mine.faction), ContactBrackets.Side.OWN,
			"the side above my faction is my side")
	assert_eq(ContactBrackets.side_of(_ship(w, w.narn), mine.faction), ContactBrackets.Side.OTHER)
	assert_eq(ContactBrackets.side_of(_ship(w, w.narn), null), ContactBrackets.Side.OTHER, "no side of my own")


func test_hostile_marks_differ_in_colour_and_shape() -> void:
	assert_ne(ContactBrackets.COLORS[ContactBrackets.Side.HOSTILE],
			ContactBrackets.COLORS[ContactBrackets.Side.OWN])
	# Shape too, for red/green colourblind players: crosshair042 hostile,
	# crosshair043 for everyone else.
	assert_eq(ContactBrackets.icon_of(ContactBrackets.Side.HOSTILE).resource_path,
			"res://ui/crosshair/crosshair042.png")
	for side in [ContactBrackets.Side.OWN, ContactBrackets.Side.OTHER]:
		assert_eq(ContactBrackets.icon_of(side).resource_path, "res://ui/crosshair/crosshair043.png")


func test_in_an_arena_the_other_wings_of_my_air_group_are_hostile() -> void:
	# PvP (owner, 2026-12-16): the wings are Babylon 5's air group, all in its
	# faction; the server copies each pilot's wing onto their Character, which
	# clients receive, so the HUD can tell rivals from wingmates.
	var w := _world()
	var me := _ship(w, w.b5, "Alpha 1").get_crew()[0]
	me.wing_carrier_id = 7
	me.wing = "Alpha Wing"
	var rival := _ship(w, w.b5, "Beta 1")
	rival.get_crew()[0].wing_carrier_id = 7
	rival.get_crew()[0].wing = "Beta Wing"
	var wingmate := _ship(w, w.b5, "Alpha 2")
	wingmate.get_crew()[0].wing_carrier_id = 7
	wingmate.get_crew()[0].wing = "Alpha Wing"
	assert_eq(ContactBrackets.side_of(rival, me.faction, true, me), ContactBrackets.Side.HOSTILE,
			"another wing of my air group")
	assert_eq(ContactBrackets.side_of(wingmate, me.faction, true, me), ContactBrackets.Side.OWN, "my wing")
	assert_eq(ContactBrackets.side_of(rival, me.faction, false, me), ContactBrackets.Side.OWN,
			"outside an arena, one side")
	assert_eq(ContactBrackets.side_of(_ship(w, w.b5), me.faction, true, me), ContactBrackets.Side.OWN,
			"Babylon 5 itself is in no wing: neutral to all of them")
	assert_eq(ContactBrackets.side_of(_ship(w, w.aircrew), w.b5, true), ContactBrackets.Side.OWN,
			"factions alone: a child faction is no rival, arena or not")


func test_every_other_ship_in_the_zone_is_a_contact() -> void:
	var w := _world()
	var mine := _ship(w, w.aircrew)
	var other := _ship(w, w.aircrew, "Alpha 2")
	var narn := _ship(w, w.narn)
	var contacts := ContactBrackets.contacts_in(w.system, mine)
	assert_eq(contacts.size(), 2, "not my own ship")
	assert_has(contacts, other)
	assert_has(contacts, narn)


func test_a_crewed_fighter_is_named_for_its_pilot() -> void:
	var w := _world()
	assert_eq(ContactBrackets.label_of(_ship(w, w.aircrew, "Alpha 2")), "Alpha 2")
	var station: Ship = Content.instantiate(&"b5:hyperion")
	station.name = "EASS Hyperion"
	(w.system as System).add_ship(station)
	assert_eq(ContactBrackets.label_of(station), "EASS Hyperion")


func test_the_name_sits_to_the_right_of_the_mark_unless_the_lead_pip_is_on_it() -> void:
	var font := ThemeDB.fallback_font
	var text := "Alpha 2  4.2 km"
	var right := ContactBrackets.label_origin(font, text, ContactBrackets.BRACKET, Vector2.INF, Vector2(400, 300), SIZE)
	assert_eq(right, Vector2(ContactBrackets.BRACKET + 4.0, 4.0), "no pip: as before")
	var on_text := right + Vector2(20.0, -5.0)
	var below := ContactBrackets.label_origin(font, text, ContactBrackets.BRACKET, on_text, Vector2(400, 300), SIZE)
	assert_ne(below, right, "pip on the text: the text moves")
	assert_eq(ContactBrackets.label_origin(font, text, ContactBrackets.BRACKET, Vector2(-60, -60), Vector2(400, 300), SIZE), right,
			"pip well away from the text: stays")


func test_the_name_stays_on_the_pane_when_the_mark_is_at_its_edge() -> void:
	var font := ThemeDB.fallback_font
	var text := "Alpha 2  4.2 km"
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, ContactBrackets.LABEL_SIZE).x
	var canvas := Vector2(300, 200)
	var at := Vector2(canvas.x - 10.0, 100.0)
	var origin := ContactBrackets.label_origin(font, text, ContactBrackets.BRACKET, Vector2.INF, at, canvas)
	assert_lt(origin.x, 0.0, "flipped to the left of the mark")
	assert_gte(at.x + origin.x, 0.0, "the left end is on the pane")
	assert_lte(at.x + origin.x + width, canvas.x, "the right end is on the pane")


func test_names_of_ships_at_the_same_spot_do_not_overlap() -> void:
	# Playtest 2026-12-03: two Starfuries side by side drew their names on top
	# of each other. Each label keeps clear of the ones already drawn.
	var font := ThemeDB.fallback_font
	var at := Vector2(400, 300)
	var taken: Array[Rect2] = []
	for text in ["Alpha 1  4.2 km", "Alpha 2  4.2 km", "Alpha 3  4.2 km"]:
		var origin := ContactBrackets.label_origin(font, text, ContactBrackets.BRACKET, Vector2.INF, at, SIZE, taken)
		var box := ContactBrackets.label_box(font, text, at, origin)
		for other in taken:
			assert_false(box.intersects(other), "%s clear of the names before it" % text)
		taken.append(box)
	assert_eq(ContactBrackets.label_origin(font, "Alpha 1  4.2 km", ContactBrackets.BRACKET, Vector2.INF, at, SIZE),
			Vector2(ContactBrackets.BRACKET + 4.0, 4.0), "nothing drawn yet: to the right, as before")


func test_a_marks_distance_is_on_a_second_line() -> void:
	# Owner 2026-12-22: objects' and waypoints' distance on its own line.
	assert_eq(ContactBrackets.mark_text("Alpha 2", 4200.0), "Alpha 2\n4.2 km")
	assert_eq(ContactBrackets.mark_text("Patrol: 2 hits, 4:10 left", 850.0), "Patrol: 2 hits, 4:10 left\n850 m")


func test_a_two_line_label_is_measured_by_its_longest_line_and_both_lines() -> void:
	var font := ThemeDB.fallback_font
	var at := Vector2(400, 300)
	var one := ContactBrackets.label_box(font, "Alpha 2", at, Vector2.ZERO)
	var two := ContactBrackets.label_box(font, ContactBrackets.mark_text("Alpha 2", 4200.0), at, Vector2.ZERO)
	assert_almost_eq(two.size.x, one.size.x, 0.5, "as wide as the name, the longer line")
	assert_gt(two.size.y, one.size.y * 1.5, "two lines tall")
	assert_eq(two.position, one.position, "starting where one line does")
	# Two marks one above the other: the lower one's label no longer runs into the upper's.
	var upper_box := ContactBrackets.label_box(font, ContactBrackets.mark_text("Alpha 1", 4200.0), at,
			Vector2(ContactBrackets.BRACKET + 4.0, 4.0))
	var lower_at := at + Vector2(0.0, ContactBrackets.LABEL_SIZE + 6.0)
	var origin := ContactBrackets.label_origin(font, ContactBrackets.mark_text("Alpha 2", 4200.0),
			ContactBrackets.BRACKET, Vector2.INF, lower_at, SIZE, [upper_box] as Array[Rect2])
	assert_ne(origin, Vector2(ContactBrackets.BRACKET + 4.0, 4.0), "moved off the label above")
