extends GutTest
## Money one faction gives another every hour (#112; owner, 2026-12-30): in the Sandbox the Earth
## Alliance gives Earthforce 12,000 credits and Babylon 5 6,000, to pay for their wings, the
## first as the world starts. A restart must not give the first again, nor put off the next.
## The rules by themselves: test_economy.gd.

const HOUR := 3600 * 60  # Ticks.
const EARTHFORCE := 12_000
const BABYLON_5 := 6_000
const START := 50_000  # Babylon 5's starting money.

var galaxy: Galaxy
var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	galaxy = _galaxy()
	galaxy.start_new_world()  # The Sandbox, the default.


func after_each() -> void:
	galaxy.saver.store = null
	store.close()
	NetworkTime._tick = 0


func _galaxy() -> Galaxy:
	var g: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(g)
	return g


func _held(title: String) -> int:
	return galaxy.state.economy.treasury(galaxy.factions.find_by_name(title)).balance


## [what Earthforce has, what Babylon 5 has beyond its starting money].
func _given() -> Array:
	return [_held("Earthforce"), _held("Babylon 5") - START]


## The world saved at [param tick], and a new server continuing it. [param edit]: SQL run on the
## save in between.
func _restart(tick: int, edit := "") -> void:
	assert_eq(WorldSave.save(galaxy, store, tick, null, galaxy.saver.journal), OK)
	if edit:
		store.transaction([[edit]])
	remove_child(galaxy)
	galaxy.free()
	galaxy = _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))


## Game time goes from [param from] to [param to]: what the economy tick does for faction budgets.
func _play(from: int, to: int) -> void:
	var tick := EconomyTick.new(null)
	tick.world = galaxy.state
	tick.zones_of = func() -> Array[Node]: return []
	tick.online_characters = func() -> Array[Character]: return []
	add_child(tick)
	var t := from
	while t < to:
		tick.advance_to(t)
		t += 1800  # Half a minute: every minute's slot is seen.
	tick.advance_to(to)
	tick.free()


func test_a_new_world_pays_the_first_at_once_from_the_earth_alliance() -> void:
	assert_eq(_given(), [EARTHFORCE, BABYLON_5])
	assert_eq(_held("Earth Alliance"), 1_000_000_000_000 - EARTHFORCE - BABYLON_5)
	_play(0, HOUR - 1)
	assert_eq(_given(), [EARTHFORCE, BABYLON_5], "once")
	_play(HOUR - 1, HOUR)
	assert_eq(_given(), [2 * EARTHFORCE, 2 * BABYLON_5], "what isn't spent is kept")
	assert_eq(_held("Earth Alliance"), 1_000_000_000_000 - 2 * (EARTHFORCE + BABYLON_5), "Earthforce gives nothing")


func test_a_restart_in_the_first_hour_does_not_pay_again() -> void:
	_restart(1)
	assert_eq(_given(), [EARTHFORCE, BABYLON_5], "saved at its first tick")
	_restart(HOUR / 2)
	assert_eq(_given(), [EARTHFORCE, BABYLON_5])


func test_the_next_comes_at_the_hour_not_an_hour_after_the_restart() -> void:
	_restart(HOUR - 600)
	_play(HOUR - 600, HOUR - 1)
	assert_eq(_given(), [EARTHFORCE, BABYLON_5])
	_play(HOUR - 1, 2 * HOUR - 1)
	assert_eq(_given(), [2 * EARTHFORCE, 2 * BABYLON_5], "from the Earth Alliance still: the giver is saved")


func test_a_world_from_before_stipends_gets_its_first_when_continued() -> void:
	# Such a save: no stipend, and Earthforce with no money. (Babylon 5 keeps this first here.)
	galaxy.state.economy.ledger.sink(galaxy.state.economy.treasury(galaxy.factions.find_by_name("Earthforce")),
			EARTHFORCE, "never given")
	_restart(100, "DELETE FROM faction_payments")
	assert_eq(_given(), [EARTHFORCE, 2 * BABYLON_5], "the first, once")
	_restart(200)
	assert_eq(_given(), [EARTHFORCE, 2 * BABYLON_5], "and not again")


func test_a_new_amount_in_the_scenario_counts_from_the_next_hour() -> void:
	_restart(100, "UPDATE faction_payments SET stipend = 500")  # As if the scenario had said 500 then.
	assert_eq(_given(), [EARTHFORCE, BABYLON_5], "no first payment for a change")
	_play(100, HOUR)
	assert_eq(_given(), [2 * EARTHFORCE, 2 * BABYLON_5], "the scenario's amount, not the save's")


func test_money_spent_is_not_made_up() -> void:
	var economy := galaxy.state.economy
	var b5 := economy.treasury(galaxy.factions.find_by_name("Babylon 5"))
	economy.ledger.sink(b5, b5.balance, "spent")
	_restart(100)
	assert_eq(_held("Babylon 5"), 0, "nothing before the hour")


func test_bad_stipends_are_reported() -> void:
	for bad: Array in [["Earthforce", -1, "Earth Alliance", "below 0"], ["Earthforce", 5, "Earthfarce", "not another faction"],
			["Earthforce", 5, "Earthforce", "not another faction"], ["Raiders", 5, "", "nobody gives"]]:
		var scenario := (load(Content.path_of(&"b5:sandbox")) as Scenario).duplicate(true) as Scenario
		for f in scenario.factions:
			if f.name == bad[0]:
				f.stipend = bad[1]
				f.stipend_from = bad[2]
		assert_string_contains("; ".join(ScenarioLoader.validate(scenario, Content.registry)), bad[3])
