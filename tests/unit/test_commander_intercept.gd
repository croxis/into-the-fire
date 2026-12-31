extends GutTest
## Intercepts: a commander keeps one INTERCEPT posting for each hostile contact
## its side remembers near its ship (ThreatAssessment's memory), at the last
## known position, following it as the contact is seen again and calling it off
## (pilots back on patrol, or home) once the contact is forgotten. Pilots of
## the carrier's air group take it on their own only within their doctrine's intercept_range, breaking
## off a patrol for it, then launch for it and fly there.

const ISSUER := 99

var galaxy: Galaxy
var system: System
var b5: Faction


var _saved_tick := 0  # FlyOrders moves NetworkTime: put back for the tests after.


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	b5.doctrine = FactionDoctrine.new()
	b5.doctrine.intercept_range = 20000.0
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _carrier() -> Ship:
	var hyperion: Ship = Content.instantiate(&"b5:hyperion")
	hyperion.ship_id = galaxy.ids.next_ship()
	system.add_ship(hyperion)
	hyperion.faction_id = b5.faction_id
	hyperion.is_capital = true
	return hyperion


## A Babylon 5 pilot aboard [param carrier], in its air group's Alpha Wing.
func _pilot(carrier: Ship) -> Character:
	var pilot := carrier.spawn_crew(Character.pilot_data("Alpha 1", b5.faction_id, 0, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(carrier.ship_id, "Alpha Wing", pilot.pilot_id)
	return pilot


## The side remembers ship [param id] at [param at] ([param where]: its system).
func _remember(id: int, at: Vector3, where := "epsilon") -> void:
	b5.contact_memory[id] = {"seen": 0.0, "position": at, "system": where}


func _keep(anchor: Ship, slots_each := 2, radius := 20000.0) -> Array[Objective]:
	return CommanderIntercept.keep_intercepts_posted(galaxy.state.objectives, ISSUER, anchor,
			slots_each, radius)


# The commander --------------------------------------------------------------

func test_a_remembered_contact_near_the_ship_gets_an_intercept() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	var kept := _keep(carrier)
	assert_eq(kept.size(), 1)
	var o := kept[0]
	assert_eq(o.type, Objective.Type.INTERCEPT)
	assert_eq(o.slots, 2, "the doctrine's fighters per contact")
	assert_eq(o.faction_id, b5.faction_id, "open to the ship's side, below it too")
	assert_eq(o.params.position, Vector3(8000, 0, 0), "where it was last seen")
	assert_eq(o.params.contact_ship_id, 500)
	assert_eq(o.params.system, "epsilon")


func test_one_intercept_per_contact() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	_remember(501, Vector3(0, 0, 9000))
	var first := _keep(carrier)
	var again := _keep(carrier)
	assert_eq(first.size(), 2)
	assert_eq(again, first, "the same postings, not new ones")
	assert_eq(galaxy.state.objectives.issued_by(ISSUER).size(), 2)


func test_far_contacts_and_other_systems_draw_none() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(30000, 0, 0))  # Outside the 20 km radius.
	_remember(501, Vector3(1000, 0, 0), "elsewhere")
	assert_eq(_keep(carrier), [])


func test_no_fighters_per_contact_posts_none() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	assert_eq(_keep(carrier, 0), [])


func test_the_posting_follows_the_contact_but_not_every_drift() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	var o := _keep(carrier)[0]
	_remember(500, Vector3(8100, 0, 0))  # Within FOLLOW_DISTANCE: left alone.
	_keep(carrier)
	assert_eq(o.params.position, Vector3(8000, 0, 0))
	_remember(500, Vector3(9000, 0, 0))
	_keep(carrier)
	assert_eq(o.params.position, Vector3(9000, 0, 0), "seen somewhere new")


func test_a_forgotten_contact_is_called_off_and_its_pilots_sent_home() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	var o := _keep(carrier)[0]
	var pilot := _pilot(carrier)
	assert_eq(galaxy.state.objectives.claim(o.id, pilot.pilot_id, b5, galaxy.factions), "")
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = b5.faction_id
	carrier.get_node("Crew").remove_child(pilot)
	pilot.free()
	pilot = fighter.spawn_crew(Character.pilot_data("Alpha 1", b5.faction_id, 0, o.claims[0]))  # Launched.
	b5.contact_memory.erase(500)
	assert_eq(_keep(carrier), [])
	assert_eq(o.state, Objective.State.CANCELLED)
	var orders := galaxy.state.objectives.assigned_to(pilot.pilot_id)
	assert_eq(orders.size(), 1)
	assert_eq(orders[0].type, Objective.Type.DOCK, "home to the carrier")


# Moving bodies ---------------------------------------------------------------

## Where Babylon 5 is at [param tick], in the Epsilon Eridani system.
func _b5_at(tick: int) -> Vector3:
	return system.ephemeris.position_of(&"babylon_5", System.seconds_at(tick))


func test_an_intercept_stays_beside_what_the_contact_was_seen_by() -> void:
	# Issue 54: everything here moves with its body (B5 at 2.3 km/s, Io at 17),
	# so a point in the system's own space is left behind at once.
	system.ephemeris = Ephemeris.new(load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem)
	var narn := galaxy.factions.create("Narn Regime")
	galaxy.factions.set_score(narn, b5.top_faction, -30)
	NetworkTime._tick = 1000
	var carrier := _carrier()
	carrier.place(Transform3D(Basis(), _b5_at(1000) + Vector3(0, 3000, 0)))
	var raider := _carrier()
	raider.faction_id = narn.faction_id
	raider.place(Transform3D(Basis(), _b5_at(1000) + Vector3(8000, 0, 0)))
	carrier.detected_ships.append(raider)
	ThreatAssessment.observe(carrier, 0.0)
	var o := _keep(carrier)[0]
	var pilot := _pilot(carrier)
	TakeOrders.claim(pilot, galaxy)
	ShipLaunch.launch(carrier, pilot, galaxy.ids)
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier and s != raider)[0]
	var seated: Character = fighter.get_crew()[0]
	assert_true(FlyOrders.fly(seated))

	# A minute on, nobody having seen it since: 140 km further round the planet.
	NetworkTime._tick = 4600
	carrier.place(Transform3D(Basis(), _b5_at(4600) + Vector3(0, 3000, 0)))
	fighter.place(carrier.global_transform)
	var expected := _b5_at(4600) + Vector3(8000, 0, 0)
	assert_eq(_keep(carrier), [o], "still within the carrier's 20 km")
	assert_true(CrewOrders.in_engage_range(seated, o))
	assert_almost_eq(CrewOrders.intercept_point(seated, o) as Vector3, expected, Vector3.ONE * 0.1)
	assert_almost_eq(seated.ai_pilot.current_target(), expected, Vector3.ONE * 0.1,
			"the pilot's point moved with it, without new orders")
	var b5_velocity := system.ephemeris.velocity_of(&"babylon_5", System.seconds_at(4600))
	assert_almost_eq(seated.ai_pilot._anchor.velocity(fighter), b5_velocity, Vector3.ONE * 0.1,
			"and it keeps pace there, not at rest beside a point that races away")


# The pilots -----------------------------------------------------------------

func test_an_air_group_pilot_takes_an_intercept_and_launches_for_it() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	var o := _keep(carrier)[0]
	var pilot := _pilot(carrier)
	var staff := carrier.spawn_crew(Character.pilot_data("Ivanova", b5.faction_id, 0, galaxy.ids.next_pilot()))
	assert_false(CrewOrders.can_do(staff, o), "not a fighter pilot")
	assert_eq(TakeOrders.claim(pilot, galaxy), o)
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")
	assert_eq(system.get_ships().size(), 2, "a fighter is out")


func test_the_pilot_flies_to_the_last_known_position_and_follows_it() -> void:
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	_keep(carrier)
	var pilot := _pilot(carrier)
	TakeOrders.claim(pilot, galaxy)
	ShipLaunch.launch(carrier, pilot, galaxy.ids)
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]
	var seated: Character = fighter.get_crew()[0]
	assert_true(FlyOrders.fly(seated))
	assert_almost_eq(seated.ai_pilot.current_target(), Vector3(8000, 0, 0), Vector3.ONE * 0.01)
	_remember(500, Vector3(12000, 0, 0))
	_keep(carrier)
	assert_true(FlyOrders.fly(seated))
	assert_almost_eq(seated.ai_pilot.current_target(), Vector3(12000, 0, 0), Vector3.ONE * 0.01,
			"re-aimed where it was seen next")


func test_a_patrol_after_an_intercept_is_not_reflown_every_second() -> void:
	# FlyIntercept keeps an intercept's position to notice it move; a later
	# patrol must not look "moved" because of it.
	var carrier := _carrier()
	_remember(500, Vector3(8000, 0, 0))
	var o := _keep(carrier)[0]
	var pilot := _pilot(carrier)
	TakeOrders.claim(pilot, galaxy)
	ShipLaunch.launch(carrier, pilot, galaxy.ids)
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]
	var seated: Character = fighter.get_crew()[0]
	FlyOrders.fly(seated)
	galaxy.state.objectives.release(o.id, seated.pilot_id)
	CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, ISSUER, carrier, 3, 20000.0)
	TakeOrders.claim(seated, galaxy)
	assert_true(FlyOrders.fly(seated))
	seated.ai_pilot.waypoint_index = 2  # Partway round: a refly would restart it at 0.
	assert_true(FlyOrders.fly(seated))
	assert_eq(seated.ai_pilot.waypoint_index, 2, "still flying the same route")


# Engagement range and patrols --------------------------------------------------

## A pilot of [param anchor]'s air group flying its patrol, out in a fighter.
func _patrol_pilot(anchor: Ship) -> Character:
	var patrol := CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, ISSUER, anchor, 1, 20000.0)
	var pilot := _pilot(anchor)
	assert_eq(TakeOrders.claim(pilot, galaxy), patrol)
	ShipLaunch.launch(anchor, pilot, galaxy.ids)
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != anchor)[0]
	return fighter.get_crew()[0]


func test_npcs_engage_on_their_own_only_within_intercept_range() -> void:
	var carrier := _carrier()
	b5.doctrine.intercept_range = 5000.0
	_remember(500, Vector3(8000, 0, 0))
	var o := _keep(carrier)[0]
	var pilot := _pilot(carrier)
	assert_false(CrewOrders.can_do(pilot, o), "8 km out, past its 5 km")
	assert_null(TakeOrders.claim(pilot, galaxy), "left open, for a player")
	b5.doctrine.intercept_range = 10000.0
	assert_true(CrewOrders.can_do(pilot, o))


func test_an_intercept_assigned_outright_is_followed_out_of_range() -> void:
	var carrier := _carrier()
	b5.doctrine.intercept_range = 1000.0
	var pilot := _pilot(carrier)
	var order := galaxy.state.objectives.assign(Objective.Type.INTERCEPT, ISSUER, pilot.pilot_id, b5.faction_id,
			{"position": Vector3(15000, 0, 0), "system": "epsilon"}, "Go")
	assert_true(CrewOrders.can_do(pilot, order))


func test_no_doctrine_engages_nothing_on_its_own() -> void:
	var carrier := _carrier()
	b5.doctrine = null
	_remember(500, Vector3(1000, 0, 0))
	var o := _keep(carrier)[0]
	var pilot := _pilot(carrier)
	assert_false(CrewOrders.can_do(pilot, o))


func test_a_patrol_pilot_breaks_off_to_intercept_in_range() -> void:
	var carrier := _carrier()
	var seated := _patrol_pilot(carrier)
	_remember(500, Vector3(8000, 0, 0))
	var o := _keep(carrier)[0]
	assert_eq(TakeOrders.claim(seated, galaxy), o, "off the patrol, onto the contact")
	var patrol := CommanderPatrol.posting_of(galaxy.state.objectives, ISSUER, carrier)
	assert_false(seated.pilot_id in patrol.claims, "the patrol slot is free for someone else")


func test_a_patrol_pilot_ignores_an_intercept_out_of_range() -> void:
	var carrier := _carrier()
	b5.doctrine.intercept_range = 2000.0
	var seated := _patrol_pilot(carrier)
	_remember(500, Vector3(15000, 0, 0))
	_keep(carrier)
	var held := TakeOrders.claim(seated, galaxy)
	assert_eq(held.type, Objective.Type.PATROL, "stays on patrol")


func test_called_off_pilots_rejoin_the_patrol_if_it_has_room() -> void:
	var carrier := _carrier()
	var seated := _patrol_pilot(carrier)
	_remember(500, Vector3(8000, 0, 0))
	var o := _keep(carrier)[0]
	TakeOrders.claim(seated, galaxy)
	b5.contact_memory.erase(500)
	_keep(carrier)
	assert_eq(o.state, Objective.State.CANCELLED)
	var held := galaxy.state.objectives.claimed_by(seated.pilot_id)
	assert_eq(held.size(), 1)
	assert_eq(held[0].type, Objective.Type.PATROL, "back on patrol, not sent home")
	assert_eq(galaxy.state.objectives.assigned_to(seated.pilot_id), [])
