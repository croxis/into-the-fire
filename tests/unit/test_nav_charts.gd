extends GutTest
## The hyperspace network as a player's side knows it, their course, and the next beacon to fly
## to (#109). Ran and Proxima have no beam between them: the way is by Sol.

const Build := preload("res://tests/unit/build.gd")
const RAN := Vector3.ZERO
const SOL := Vector3(-300000, 0, 0)
const PROXIMA := Vector3(-430000, 20000, 0)

var galaxy: Galaxy
var ran: System
var sol: System
var hyperspace: System
var ea: Faction
var ship: Ship
var me: Character
var charts: NavCharts


func before_each() -> void:
	galaxy = Build.galaxy(self)
	ea = galaxy.factions.create("Earth Alliance")
	ran = Build.system(galaxy, "Ran", RAN, true)
	sol = Build.system(galaxy, "Sol", SOL, true)
	Build.system(galaxy, "Proxima", PROXIMA, true)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	charts = galaxy.charts


## The player's ship, in [param where] at [param at].
func _fly(where: System, at := Vector3.ZERO) -> void:
	ship = Build.starfury(galaxy, where, ea, at)
	me = Build.player(galaxy, ship, "Ivanova")
	_sense()


func _sense() -> void:
	ship.beam.sense()
	charts.update()


func _move(at: Vector3) -> void:
	ship.place(Transform3D(Basis(), at))
	_sense()


func _beacon(title: String) -> SpaceObject:
	return hyperspace.get_node("ships/%s Beacon" % title)


func _id(title: String) -> int:
	return _beacon(title).ship_id


# --- The chart -------------------------------------------------------------------

func test_the_chart_has_owners_gates_beams_and_where_the_player_is() -> void:
	sol.claimed_by_id = galaxy.factions.create("Earthforce", false, false, ea).faction_id
	_fly(ran)
	assert_eq(charts.chart.stars.size(), 3)
	assert_eq(charts.chart.stars[_id("Sol")], {"place": SOL, "charted": true, "title": "Sol", "owner": ea.faction_id,
			"gate": true}, "the top-level faction owns it")
	assert_eq(charts.chart.stars[_id("Ran")].owner, 0)
	assert_eq(charts.chart.beams.size(), 4, "two beams")
	assert_eq(charts.chart.here, _id("Ran"))


func test_it_follows_the_world() -> void:
	_fly(ran)
	sol.claimed_by_id = ea.faction_id
	sol.get_node("ships/Gate").free()
	charts.update()
	assert_eq(charts.chart.stars[_id("Sol")].owner, ea.faction_id)
	assert_false(charts.chart.stars[_id("Sol")].gate)


func test_an_unexplored_star_shows_only_where_a_known_beam_ends_and_says_nothing() -> void:
	charts.unexplored[ea.faction_id] = {"Sol": true, "Proxima": true}
	_fly(ran)
	assert_eq(charts.chart.stars.keys().size(), 2)
	assert_eq(charts.chart.stars[_id("Sol")], {"place": SOL, "charted": false})
	assert_false(charts.chart.stars.has(_id("Proxima")), "beyond the edge of what is known")
	assert_eq(charts.title_of(_id("Sol")), "Uncharted")
	assert_eq(charts.chart.beams.size(), 2)


# --- The course ------------------------------------------------------------------

func test_the_route_goes_by_sol() -> void:
	_fly(ran)
	assert_eq(charts.route_from(ship, _id("Proxima")), PackedInt64Array([_id("Ran"), _id("Sol"), _id("Proxima")]))


func test_the_next_beacon_is_sol_then_proxima() -> void:
	_fly(hyperspace, Vector3(-100000, 500, 0))
	assert_eq(charts.waypoint(ship, _id("Proxima")).id, _id("Sol"))
	assert_eq(charts.waypoint(ship, _id("Ran")).id, _id("Ran"), "either way along a beam")
	_move(SOL + Vector3(5000, 0, 0))
	assert_eq(charts.waypoint(ship, _id("Proxima")).id, _id("Proxima"), "in Sol's halo, on to the next")


func test_without_a_signal_there_is_no_waypoint_and_with_it_back_there_is() -> void:
	_fly(hyperspace, Vector3(-100000, 500, 0))
	charts.set_course(_id("Proxima"))
	assert_eq(CourseMarker.mark_for(galaxy, me).id, _id("Sol"))
	_move(Vector3(-100000, 3500, 0))
	assert_eq(CourseMarker.mark_for(galaxy, me), {}, "off the beam")
	assert_eq(charts.course, _id("Proxima"), "the course itself stays")
	assert_true(charts.route_from(ship, charts.course).is_empty())
	_move(Vector3(-100000, 2000, 0))
	assert_eq(CourseMarker.mark_for(galaxy, me).id, _id("Sol"))
	_move(RAN + Vector3(0, 25000, 0))
	assert_eq(CourseMarker.mark_for(galaxy, me).id, _id("Sol"), "in a halo, far off every beam")
	_move(RAN + Vector3(0, 90000, 0))
	assert_eq(CourseMarker.mark_for(galaxy, me), {}, "out of the halo")


func test_no_waypoint_without_a_course_or_outside_hyperspace() -> void:
	_fly(hyperspace, Vector3(-100000, 0, 0))
	assert_eq(CourseMarker.mark_for(galaxy, me), {})
	assert_eq(CourseMarker.mark_for(galaxy, null), {})


func test_a_course_ends_where_it_leads() -> void:
	_fly(ran)
	charts.set_course(_id("Ran"))
	assert_eq(charts.course, 0, "there already")
	charts.set_course(_id("Sol"))
	charts.update()
	assert_eq(charts.course, _id("Sol"))
	ship.free()
	await wait_process_frames(1)
	var there := Build.starfury(galaxy, sol, ea)
	there.spawn_crew(Character.pilot_data("Ivanova", ea.faction_id, multiplayer.get_unique_id(), galaxy.ids.next_pilot(),
			(galaxy.get_node("Players/Ivanova") as Player).player_id, 0))
	charts.update()
	assert_eq(charts.course, 0)


func test_the_server_refuses_a_course_to_what_the_player_was_not_told_of() -> void:
	charts.unexplored[ea.faction_id] = {"Sol": true, "Proxima": true}
	_fly(hyperspace, Vector3(-100000, 0, 0))
	charts.course_for_peer(multiplayer.get_unique_id(), _id("Proxima"))
	assert_false(charts.passes_by(ship, _id("Sol")))
	charts.course_for_peer(multiplayer.get_unique_id(), 12345)
	assert_false(charts.passes_by(ship, _id("Sol")))


# --- Gates passed on the way -------------------------------------------------------

func test_a_beacon_passed_on_the_way_keeps_its_gate_shut() -> void:
	_fly(hyperspace, SOL + Vector3(20000, 0, 0))
	charts.set_course(_id("Proxima"))
	var route := _beacon("Sol").get_component(BeaconRoute) as BeaconRoute
	var drive := sol.get_node("ships/Gate").get_component(JumpDrive) as JumpDrive
	route.server_tick(1)
	_move(SOL + Vector3(10000, 0, 0))
	route.server_tick(2)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)
	charts.set_course(_id("Sol"))
	route.server_tick(3)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "a change of mind on the spot")


func test_without_a_course_a_gate_opens_as_before() -> void:
	_fly(hyperspace, SOL + Vector3(20000, 0, 0))
	var route := _beacon("Sol").get_component(BeaconRoute) as BeaconRoute
	route.server_tick(1)
	_move(SOL + Vector3(10000, 0, 0))
	route.server_tick(2)
	assert_eq((sol.get_node("ships/Gate").get_component(JumpDrive) as JumpDrive).target, TimedEffect.Target.OPEN)


func test_a_restarted_world_starts_without_a_course_but_keeps_its_new_chart() -> void:
	_fly(ran)
	charts.set_course(_id("Proxima"))
	galaxy._world_restarted()
	assert_eq(charts.course, 0)
	assert_eq(charts.chart.stars.size(), 3)
