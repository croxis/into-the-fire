extends GutTest
## The economy tick (economy slice 4, #32): server only, once a minute of game
## time (netfox's tick, so it stands still with EmptyPause and carries on
## across saves, never catching up), each zone on its own staggered timer.
## Tests drive it by hand with advance_to; the real game calls it each frame.

const PERIOD := 60  # Ticks a "minute" in these tests.

var tick: EconomyTick
var ran: Array = []  # [zone name, tick] for each zone run.
var zones: Array[Node] = []
var world: WorldState
var _peer: ENetMultiplayerPeer


func before_each() -> void:
	ran = []
	zones = []
	for zone_name in ["Sol", "Hyperspace", "Ran"]:  # Run in name order whatever their order here.
		var zone: Node = autofree(Node.new())
		zone.name = zone_name
		zones.append(zone)
	world = WorldState.new()
	tick = EconomyTick.new(null)
	tick.period_ticks = PERIOD
	tick.world = world
	tick.zones_of = func() -> Array[Node]: return zones
	tick.online_characters = func() -> Array[Character]: return []
	tick.zone_ticked.connect(func(zone: Node, seconds: float) -> void:
			ran.append([String(zone.name), _now, seconds]))
	add_child_autofree(tick)


func after_each() -> void:
	if _peer:
		get_tree().set_multiplayer(null, tick.get_path())
		_peer.close()
		_peer = null


var _now := 0


func _advance(from: int, to: int) -> void:
	for t in range(from, to + 1):
		_now = t
		tick.advance_to(t)


func test_each_zone_runs_once_a_minute_on_its_own_timer() -> void:
	_advance(0, 2 * PERIOD)
	# Hyperspace, Ran, Sol in name order: offsets 0, 20, 40.
	assert_eq(ran.map(func(r: Array) -> Array: return [r[0], r[1]]), [
		["Ran", 20], ["Sol", 40], ["Hyperspace", 60], ["Ran", 80], ["Sol", 100], ["Hyperspace", 120],
	])
	assert_eq(ran[0][2], 1.0, "a minute of game time: 60 ticks at netfox's 60 a second")


func test_nothing_runs_on_the_tick_it_starts() -> void:
	_advance(40, 40)  # A world built (or loaded) at tick 40: Sol's slot.
	assert_eq(ran, [], "it starts counting from here")
	_advance(41, 60)
	assert_eq(ran.size(), 1)


func test_a_paused_tick_runs_nothing_and_catches_nothing_up() -> void:
	_advance(0, 30)
	ran.clear()
	for i in 500:  # EmptyPause holds the tick still: frames pass, ticks don't.
		tick.advance_to(30)
	assert_eq(ran, [])


func test_a_jump_runs_each_zone_at_most_once() -> void:
	_advance(0, 1)
	_now = 10_000  # A machine that froze, or a big tick jump: no catch-up.
	tick.advance_to(10_000)
	assert_eq(ran.size(), 3)


func test_a_tick_going_back_starts_again() -> void:
	_advance(0, 50)
	ran.clear()
	_now = 5
	tick.advance_to(5)  # A restart put the tick back.
	assert_eq(ran, [])
	_advance(6, 20)
	assert_eq(ran.size(), 1, "Ran at 20 again")


func test_nothing_runs_on_a_client() -> void:
	var client := SceneMultiplayer.new()
	_peer = ENetMultiplayerPeer.new()
	_peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	client.multiplayer_peer = _peer
	get_tree().set_multiplayer(client, tick.get_path())
	_advance(0, 3 * PERIOD)
	assert_eq(ran, [])


func test_production_runs_in_its_zone() -> void:
	var station := SpaceObject.new()
	station.cargo.capacity_m3 = -1.0
	var p := Production.new()
	station.add_child(p)
	var well := Recipe.new()  # A raw source, so no inputs to stock.
	well.outputs = {&"b5:water": 1}
	well.cycle_seconds = 0.5  # These tests' minute is 60 ticks: 1 s of game time.
	p.recipe = well
	var zone := _Zone.new()
	zone.name = "Io"
	add_child_autofree(zone)
	zone.add_child(station)
	zones = [zone]
	_advance(0, PERIOD)
	assert_eq(station.cargo.units(&"b5:water"), 2, "two cycles in its minute")
	assert_eq(ran.size(), 1, "then the zone's hook (hangars, #48)")


func test_a_planets_batch_comes_on_the_hour() -> void:
	var station := SpaceObject.new()
	station.cargo.capacity_m3 = -1.0
	var market := Market.new()
	station.add_child(market)
	var zone := _Zone.new()
	zone.name = "Jupiter"
	add_child_autofree(zone)
	zone.add_child(station)
	zones = [zone]
	var body := BodyEconomy.new()
	body.civilian_population = 60_000  # Water: 120 an hour.
	market.planet = PlanetMarket.new(body, market)
	market.planet.open()
	station.cargo.add(&"b5:water", 1000)
	tick.period_ticks = 60 * 60  # A real minute here: needs per hour.
	var an_hour := roundi(body.demand_per_hour(Content.registry.good(&"b5:water")))
	assert_gt(an_hour, 0)
	_advance(0, 59 * 60 * 60)
	assert_eq(station.cargo.units(&"b5:water"), 1000, "nothing for 59 minutes")
	_advance(59 * 60 * 60, 60 * 60 * 60)
	assert_eq(station.cargo.units(&"b5:water"), 1000 - an_hour, "then an hour's water")
	_advance(60 * 60 * 60, 119 * 60 * 60)
	assert_eq(station.cargo.units(&"b5:water"), 1000 - an_hour, "and none till the next hour")


func test_budget_period_runs_every_hour_of_play() -> void:
	tick.minutes_per_budget = 3
	var ea := world.factions.create("Earth Alliance")
	var b5 := world.factions.create("Babylon 5", true, true, ea)
	world.economy.ledger.mint(world.economy.treasury(ea), 10_000, "test")
	world.economy.set_stipend(b5, 100)
	_advance(0, 3 * PERIOD - 1)
	assert_eq(world.economy.treasury(b5).balance, 0)
	_advance(3 * PERIOD, 6 * PERIOD)
	assert_eq(world.economy.treasury(b5).balance, 200, "at 3 and 6 minutes")


func test_connected_players_serve_their_faction() -> void:
	var b5 := world.factions.create("Babylon 5", true)
	world.economy.set_severance(b5, 10)
	world.economy.ledger.mint(world.economy.treasury(b5), 1000, "test")  # Severance is paid from it.
	var c: Character = autofree(Character.new())
	c.faction_registry = world.factions
	c.pilot_id = 70
	c._player_pilot_id = 2
	b5.add_member(c)
	tick.online_characters = func() -> Array[Character]: return [c]
	tick.period_ticks = 3600  # A real minute, so 60 s of service each.
	for minute in 61:  # An hour, a jump a minute.
		tick.advance_to(minute * 3600)
	assert_eq(world.economy.leave_faction(c), 10, "one hour at the lowest rank")


# The real game --------------------------------------------------------------

func test_it_runs_only_in_a_built_world_on_the_server() -> void:
	var galaxy: Galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	assert_false(galaxy.economy_tick.should_run(), "no world yet")
	galaxy.active_galaxy = true
	assert_true(galaxy.economy_tick.should_run())
	galaxy._builder = WorldBuilder.new(galaxy)
	assert_false(galaxy.economy_tick.should_run(), "being built or loaded")
	galaxy._builder = null
	galaxy._ending = true
	assert_false(galaxy.economy_tick.should_run(), "being taken down")
	galaxy._ending = false


func test_it_pauses_with_the_server() -> void:
	var galaxy: Galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.active_galaxy = true
	galaxy.empty_pause.pause()
	assert_false(galaxy.economy_tick.can_process(), "its frames stop with the tree")
	galaxy.empty_pause.resume()
	get_tree().paused = false
	assert_true(galaxy.economy_tick.can_process())


## A zone: only its objects are asked for, as of a System.
class _Zone extends Node:
	func get_objects() -> Array[SpaceObject]:
		var out: Array[SpaceObject] = []
		out.assign(get_children().filter(func(n: Node) -> bool: return n is SpaceObject))
		return out
