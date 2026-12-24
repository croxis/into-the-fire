extends GutTest
## The capital helm's HUD (owner, 2026-12-21): velocity on the ship's three axes
## and whether autobreak and autospin are on, for whoever sits at the helm.

const SCREEN := Vector2i(1920, 1080)

var galaxy: Galaxy
var system: System
var ship: Ship
var console: Console
var helm: HelmCapability
var hud: HudLayer


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	console = ship.get_node("Consoles/Helm")
	helm = console.get_capability(HelmCapability) as HelmCapability
	var screen := SubViewport.new()
	screen.size = SCREEN
	add_child_autofree(screen)
	hud = HudLayer.new()
	screen.add_child(hud)


func _shown() -> HelmHud:
	hud.show_console(console, console.hud_scene)
	return hud.console_hud as HelmHud


func test_the_helm_shows_velocity_on_the_ships_own_axes() -> void:
	ship.place(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3.ZERO))  # Its nose along -X.
	ship.linear_velocity = Vector3(-30.5, 5.5, 10.5)
	var shown := _shown()
	assert_not_null(shown)
	shown.update()
	assert_true(shown.get_node("Velocity").visible)
	assert_eq(shown.get_node("Velocity/Forward").current_velocity, 30)
	assert_eq(shown.get_node("Velocity/Vertical").current_velocity, 5)
	assert_eq(shown.get_node("Velocity/Sideways").current_velocity, -10)


func test_it_shows_whether_flight_assist_is_on() -> void:
	var shown := _shown()
	helm.autobreak = true
	helm.autospin = false
	shown.update()
	assert_eq(shown.get_node("Assist/Autobreak").text, "Autobreak: On")
	assert_eq(shown.get_node("Assist/Autospin").text, "Autospin: Off")
	helm.autobreak = false
	helm.autospin = true
	shown.update()
	assert_eq(shown.get_node("Assist/Autobreak").text, "Autobreak: Off")
	assert_eq(shown.get_node("Assist/Autospin").text, "Autospin: On")


func test_no_velocity_or_autobreak_in_hyperspace() -> void:
	system.velocity_shown = false
	system.autobreak_works = false
	var shown := _shown()
	shown.update()
	assert_false(shown.get_node("Velocity").visible)
	assert_false(shown.get_node("Assist/Autobreak").visible)
	assert_true(shown.get_node("Assist/Autospin").visible)


func test_the_indicators_sit_in_the_bottom_right_corner() -> void:
	var shown := _shown()
	await wait_process_frames(2)  # Laid out.
	var rect: Rect2 = (shown.get_node("Assist") as Control).get_global_rect()
	assert_true(Rect2(Vector2.ZERO, SCREEN).encloses(rect), "on screen: %s" % rect)
	assert_gt(rect.position.x, SCREEN.x * 0.75)
	assert_gt(rect.position.y, SCREEN.y * 0.75)
	assert_eq(shown.mouse_filter, Control.MOUSE_FILTER_IGNORE, "clicks go through to the console list")


func test_leaving_the_helm_takes_it_away() -> void:
	_shown()
	hud.hide_console(console)
	assert_null(hud.console_hud)


func test_in_hyperspace_it_shows_the_tachyon_signal() -> void:
	# Owner, 2026-12-22: as in the Starfury's cockpit. A cargo shuttle's virtual
	# helm uses this HUD too.
	var shown := _shown()
	shown.update()
	assert_false(shown.get_node("Assist/Tachyon").visible, "nothing to receive in a star system")
	var hyperspace := Content.instantiate(&"b5:hyperspace") as System
	galaxy.zones.add_system(hyperspace)
	var shuttle: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	shuttle.ship_id = galaxy.ids.next_ship()
	hyperspace.add_ship(shuttle)
	var seat: Console = shuttle.find_children("*", "Console", true, false)[0]
	hud.show_console(seat, seat.hud_scene)
	shown = hud.console_hud as HelmHud
	assert_not_null(shown, "the virtual helm's HUD")
	shuttle.beam.receive(0.734, Vector3.UP)
	shown.update()
	assert_true(shown.get_node("Assist/Tachyon").visible)
	assert_eq(shown.get_node("Assist/Tachyon").text, "Tachyon: 73%")


func test_the_raider_fighter_has_the_helm_hud() -> void:
	# Owner, 2026-12-23: its cockpit has no instruments, so its pilot gets the
	# Hyperion's helm HUD.
	var raider: Ship = Content.instantiate(&"b5:raider_fighter")
	raider.ship_id = galaxy.ids.next_ship()
	system.add_ship(raider)
	var cockpit := raider.get_node("Consoles/Cockpit") as Console
	assert_eq(cockpit.hud_scene, load("res://ui/hud/helm_hud.tscn"))
	hud.show_console(cockpit, cockpit.hud_scene)
	var shown := hud.console_hud as HelmHud
	assert_not_null(shown)
	if shown == null:
		return
	raider.linear_velocity = Vector3(0, 0, -30.5)
	shown.update()
	assert_true(shown.visible, "bound to its helm")
	assert_eq(shown.get_node("Velocity/Forward").current_velocity, 30)
	assert_true(shown.get_node("Assist/Autobreak").visible)
