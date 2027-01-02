extends GutTest
## A dogfight of two NPCs as the score of their sides changes (#122): begun by war, ended by peace, which
## fighting back (DamageLog) and bolts already on their way must not undo. The rules: test_score_changes.gd.

const Ticks := preload("res://tests/unit/ticks.gd")
const SECOND := 60

var galaxy: Galaxy
var space: System
var ea: Faction
var narn: Faction
var _hits := 0
var _now := 1000
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	narn = galaxy.factions.create("Narn Regime")
	for side: Faction in [ea, narn]:
		side.doctrine = FactionDoctrine.new()
		side.doctrine.intercept_range = 20_000.0
	space = preload("res://systems/system_template.tscn").instantiate()
	space.name = "Ran"
	galaxy.zones.add_system(space)
	galaxy.happenings.ship_attacked.connect(func(_a: int, _b: int, _c: int, _d: int) -> void: _hits += 1)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _fighter(side: Faction, at: Vector3, toward: Vector3) -> Character:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	space.add_ship(ship)
	ship.faction_id = side.faction_id
	ship.place(Transform3D(Basis.looking_at(toward), at))
	ship.invulnerable = true  # The fight would be over too soon.
	var pilot := ship.spawn_crew(Character.pilot_data(side.resource_name, side.faction_id, 0, galaxy.ids.next_pilot()))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	return pilot


func _fly(seconds: int) -> void:
	await Ticks.run(seconds * SECOND, _now, 4)
	_now += seconds * SECOND
	NetworkTime._tick = _now


## Each sees the other, as their sensors would tell them twice a second.
func _see_each_other(a: Ship, b: Ship) -> void:
	a.detected_ships.assign([b])
	b.detected_ships.assign([a])


func test_a_dogfight_starts_with_war_and_stops_with_peace() -> void:
	var one := _fighter(ea, Vector3.ZERO, Vector3.FORWARD)
	var two := _fighter(narn, Vector3(200, 0, -2500), Vector3.BACK)
	_see_each_other(one.current_ship, two.current_ship)
	await _fly(5)
	assert_eq(_hits, 0, "neutral: they leave each other alone")
	assert_eq(FactionScores.change_to(galaxy, ea, narn, -30), "")
	await _fly(25)
	assert_gt(_hits, 0, "war: they fight")
	assert_true(one.current_ship.damage_log.was_hit_by(two.current_ship.ship_id)
			or two.current_ship.damage_log.was_hit_by(one.current_ship.ship_id))
	assert_eq(FactionScores.change_to(galaxy, ea, narn, 0), "")
	await _fly(12)  # The last bolts are gone after 10 s.
	_hits = 0
	assert_null(one.ai_pilot.engaged_target(), "peace: no longer after each other")
	assert_null(two.ai_pilot.engaged_target())
	await _fly(20)
	assert_eq(_hits, 0, "nor does either begin again")
