extends GutTest
## ForwardMarker (owner, 2026-12-14): the pilot's HUD always shows the ship's
## nose, crosshair180, whether or not a target is selected, at a navigation
## station (a Helm).

const ForwardMarker := preload("res://ui/hud/forward_marker.gd")

var galaxy: Galaxy
var system: System
var aircrew: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	aircrew = galaxy.factions.create("Aircrew", true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)


func _ship(at: Vector3, basis := Basis()) -> Ship:
	var s: Ship = Content.instantiate(&"b5:aurora_starfury")
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = aircrew.faction_id
	s.place(Transform3D(basis, at))
	return s


func test_the_mark_is_ahead_of_the_nose() -> void:
	var fighter := _ship(Vector3(0, 0, 3000))
	var point := ForwardMarker.forward_point(fighter)
	assert_almost_eq(point.distance_to(fighter.global_position), ForwardMarker.DISTANCE, 0.01)
	assert_almost_eq((point - fighter.global_position).normalized().dot(-fighter.global_basis.z), 1.0, 1e-6,
			"straight out of the nose (-Z)")


func test_it_follows_the_nose_when_the_ship_turns() -> void:
	var fighter := _ship(Vector3(0, 0, 3000), Basis(Vector3.UP, PI / 2.0))
	var point := ForwardMarker.forward_point(fighter)
	assert_almost_eq((point - fighter.global_position).normalized().dot(-fighter.global_basis.z), 1.0, 1e-6)


func test_only_whoever_flies_the_ship_gets_the_mark() -> void:
	var fighter := _ship(Vector3(0, 0, 3000))
	var pilot := fighter.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	var cockpit := fighter.get_node("Consoles/Cockpit") as Console
	cockpit.occupy(pilot)
	assert_eq(ForwardMarker.flown_by(pilot), fighter)
	cockpit.vacate()
	assert_null(ForwardMarker.flown_by(pilot), "not at the helm")
	assert_null(ForwardMarker.flown_by(null))
