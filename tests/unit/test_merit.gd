extends GutTest
## Merit (#111; owner, 2026-12-30): what earns it, how it is split, when it is safe, what being
## shot down costs, and the ranks it brings and takes. The patrols' merit is in
## test_promotion.gd, whose world has their waypoints and beams.

const Build := preload("res://tests/unit/build.gd")
const RAIDER := &"b5:raider_fighter"  # 50 hull.
const SHUTTLE := &"b5:ea_shuttle_cargo"
const PARTS := &"b5:machined_parts"
const PEER := 77

var galaxy: Galaxy
var system: System
var earthforce: Faction
var raiders: Faction
var base: Ship
var ann: Character
var merit: Merit


func before_each() -> void:
	galaxy = Build.galaxy(self)
	merit = galaxy.merit
	earthforce = _faction("Earthforce", ["Crewman", "Petty Officer", "Ensign", "Lieutenant", "Commander"],
			{"Petty Officer": 25, "Ensign": 100, "Lieutenant": 300})
	earthforce.merit_rules.senior_rank = "Ensign"
	raiders = _faction("Raiders", ["Recruit", "Raider", "Lieutenant", "Captain"], {"Raider": 50, "Lieutenant": 300})
	raiders.merit_rules.stolen_per_100_cr = 1
	galaxy.factions.set_score(raiders, earthforce, -30)
	system = Build.system(galaxy, "Here")
	base = Build.station(galaxy, system, "Io", earthforce)
	ann = _player("Ann")


func _faction(title: String, ladder: Array, takes: Dictionary) -> Faction:
	var f := galaxy.factions.create(title, true)
	f.ranks = PackedStringArray(ladder)
	f.merit_rules = MeritRules.new()
	f.merit_rules.ranks.assign(takes)
	return f


## Out in a Starfury, unless [param craft] says.
func _player(who: String, side := earthforce, craft := Build.STARFURY) -> Character:
	var at := Vector3(0, 0, 20_000 * (galaxy.ids.next_ship() + 1))
	return Build.player(galaxy, Build.ship(galaxy, system, craft, side, at), who)


func _enemy(id := RAIDER) -> Ship:
	return Build.ship(galaxy, system, id, raiders, Vector3(0, 0, -20_000 * (galaxy.ids.next_ship() + 1)))


func _hit(target: Ship, by: Character, damage: float) -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, damage, by.current_ship)
	shot.sign(by)
	target.take_shot(damage, shot)


func _total(who := ann) -> int:
	return merit.status_of(who).total


func _record(who := ann) -> Merit.Record:
	return galaxy.state.merit[who.get_player_id()][who.faction.resource_name]


## [param who] has [param total] merit, [param fresh] of it since the last docking, and the rank it brings.
func _has(total: int, fresh: int, who := ann) -> void:
	merit.award(who.get_player_id(), who.faction, total)
	_record(who).since_docking = fresh
	var rank := who.faction.merit_rules.rank_for(total, who.faction.get_ranks())
	if rank > 0:
		who.rank = rank
		galaxy.state.promote(who.get_player_id(), who.faction.resource_name, who.rank_name())


func _dock(who: Character) -> Character:
	var id := who.get_player_id()
	assert_true(DockingPolicy.bring_aboard(base, who.current_ship), "docked")
	merit.check()
	return galaxy.zones.player_character(id)


## [param who]'s ship is destroyed and they come back aboard the base.
func _shot_down(who: Character) -> Character:
	var id := who.get_player_id()
	who.current_ship.destroy()
	return galaxy.zones.player_character(id)


# Fighting ---------------------------------------------------------------------

func test_a_fighter_destroyed_earns_ten_and_a_capital_a_hundred() -> void:
	var enemy := _enemy()
	_hit(enemy, ann, 20)
	assert_eq(_total(), 0, "only once it is destroyed")
	_hit(enemy, ann, 1000)
	assert_eq(_total(), 10)
	_hit(_enemy(&"b5:raider_carrier"), ann, 100_000)
	assert_eq(_total(), 110)


func test_a_kill_is_split_by_damage_done() -> void:
	var bob := _player("Bob")
	var enemy := _enemy()
	_hit(enemy, ann, 20)
	_hit(enemy, bob, 900)
	assert_eq(_total(), 4)
	assert_eq(_total(bob), 6)


func test_an_npcs_part_is_nobodys() -> void:
	var npc := Build.npc(galaxy, Build.starfury(galaxy, system, earthforce, Vector3(0, 9000, 0)), "Npc")
	var enemy := _enemy()
	_hit(enemy, npc, 30)
	_hit(enemy, ann, 900)
	assert_eq(_total(), 4)
	assert_eq(galaxy.state.merit.keys(), [ann.get_player_id()])


func test_parts_of_a_point_are_kept_for_the_next() -> void:
	for i in 3:
		merit.award(ann.get_player_id(), earthforce, 10.0 / 3.0)
	assert_eq(_total(), 10, "not three times 3")


func test_raiders_earn_it_though_their_side_pays_nothing() -> void:
	var rae := _player("Rae", raiders, RAIDER)
	_hit(Build.starfury(galaxy, system, earthforce, Vector3(0, 50_000, 0)), rae, 5000)
	assert_eq(_total(rae), 10)


func test_a_faction_without_rules_gives_none() -> void:
	earthforce.merit_rules = null
	_hit(_enemy(), ann, 1000)
	assert_eq(galaxy.state.merit, {} as Dictionary[int, Dictionary])
	assert_eq(merit.status_of(ann), {})


func test_the_servers_setting_multiplies_it() -> void:
	merit.rate = 2.5
	_hit(_enemy(), ann, 1000)
	assert_eq(_total(), 25)


# Guarding ---------------------------------------------------------------------

func _guard(minutes: int) -> Ship:
	var shuttle := Build.ship(galaxy, system, SHUTTLE, earthforce, ann.current_ship.global_position + Vector3(1000, 0, 0))
	var npc := Build.npc(galaxy, shuttle, "Fischer")
	galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, 0, npc.pilot_id, earthforce.faction_id, {
		"anchor_ship_id": base.ship_id, "system": "Here", "craft_id": shuttle.ship_id,
		"from_id": base.ship_id, "from_system": "Here", "to_id": base.ship_id, "to_system": "Here",
		"good": &"b5:water", "units": 1, "step": CargoRun.Step.HOME, "sold": 0, "spent": 0, "earned": 0}, "Carry")
	_beside(minutes)
	return shuttle


func _beside(minutes: int) -> void:
	for i in roundi(minutes * 3600.0 / EscortPay.CHECK_TICKS):
		galaxy.escort_pay.check()


func test_guarding_a_cargo_ship_earns_one_a_minute_when_it_docks() -> void:
	var shuttle := _guard(3)
	assert_eq(_total(), 0)
	DockingPolicy.bring_aboard(base, shuttle)
	assert_eq(_total(), 3, "though the treasury is empty")


func test_a_cargo_ship_lost_earns_nothing() -> void:
	_guard(3).destroy()
	assert_eq(_total(), 0)


func test_a_guard_shot_down_loses_the_minutes_until_then() -> void:
	var shuttle := _guard(3)
	_shot_down(ann)
	ann = _player("Ann")
	ann.current_ship.place(Transform3D(Basis(), shuttle.global_position + Vector3(1000, 0, 0)))
	_beside(2)
	DockingPolicy.bring_aboard(base, shuttle)
	assert_eq(_total(), 2)


# Stolen cargo -----------------------------------------------------------------

## Rae, aboard a Raider carrier with [param lots] ([units, paid]) of parts in a shuttle there, sells them all.
func _sell_parts(lots: Array) -> Character:
	var carrier := Build.ship(galaxy, system, &"b5:raider_carrier", raiders, Vector3(0, 100_000, 0))
	var market := carrier.get_component(Market) as Market
	market.hold.set_target(PARTS, 10_000)
	market.fund()
	galaxy.state.economy.ledger.mint(market.fund(), 1_000_000, "test")
	var shuttle := Build.ship(galaxy, system, SHUTTLE, raiders, Vector3(0, 110_000, 0))
	var rae := Build.player(galaxy, shuttle, "Rae")
	var units := 0
	for lot: Array in lots:
		shuttle.cargo.put(CargoPayers.wallet_payer(rae).with(PARTS, lot[0], lot[1]))
		units += lot[0]
	var id := shuttle.ship_id
	assert_true(DockingPolicy.bring_aboard(carrier, shuttle), "docked")
	rae = galaxy.zones.player_character(rae.get_player_id())
	assert_eq(market.trade(rae, PARTS, units, true, 0, false, id), "")
	return rae


func test_stolen_cargo_sold_to_the_carrier_earns_one_for_every_100_credits() -> void:
	assert_eq(_total(_sell_parts([[40, 0]])), 30, "40 at 75 cr")


func test_goods_they_bought_earn_nothing() -> void:
	assert_eq(_total(_sell_parts([[40, 6000]])), 0)


func test_loot_among_goods_they_bought_counts_less_what_those_cost() -> void:
	assert_eq(_total(_sell_parts([[20, 1000], [20, 0]])), 20)


func test_stolen_cargo_earns_nothing_where_the_rules_say_so() -> void:
	raiders.merit_rules.stolen_per_100_cr = 0
	assert_eq(_total(_sell_parts([[40, 0]])), 0)


# Docking and promotion --------------------------------------------------------

func test_promotion_waits_for_docking() -> void:
	merit.award(ann.get_player_id(), earthforce, 25)
	merit.check()
	assert_eq(ann.rank_name(), "Crewman")
	ann = _dock(ann)
	assert_eq(ann.rank_name(), "Petty Officer")
	assert_eq(galaxy.state.promoted_rank(ann.get_player_id(), "Earthforce"), "Petty Officer")
	assert_eq(merit.status_of(ann).at_risk, 0, "safe")
	assert_string_contains(base.comms.reply, "promoted to Petty Officer")


func test_one_short_is_not_enough() -> void:
	merit.award(ann.get_player_id(), earthforce, 24)
	ann = _dock(ann)
	assert_eq(ann.rank_name(), "Crewman")


func test_enough_for_several_ranks_brings_the_highest() -> void:
	merit.award(ann.get_player_id(), earthforce, 5000)
	ann = _dock(ann)
	assert_eq(ann.rank_name(), "Lieutenant", "Commander has no merit: players don't earn it")
	assert_eq(merit.status_of(ann).next, "")


func test_merit_earned_aboard_is_safe_at_once() -> void:
	ann = _dock(ann)
	merit.award(ann.get_player_id(), earthforce, 25)
	merit.check()
	assert_eq(ann.rank_name(), "Petty Officer")
	assert_eq(merit.status_of(ann).at_risk, 0)


func test_it_is_kept_apart_by_faction() -> void:
	merit.award(ann.get_player_id(), raiders, 60)
	ann = _dock(ann)
	assert_eq(ann.rank_name(), "Crewman")
	assert_eq(_total(), 0)


# Shot down --------------------------------------------------------------------

func test_shot_down_with_320_of_which_20_new_leaves_298() -> void:
	_has(320, 20)
	assert_eq(merit.status_of(ann).at_risk, 22)
	ann = _shot_down(ann)
	assert_eq(_total(), 298)
	assert_eq(ann.rank_name(), "Ensign", "demoted at once: a Lieutenant needs 300")
	assert_eq(galaxy.state.promoted_rank(ann.get_player_id(), "Earthforce"), "Ensign")
	merit.check()
	assert_string_contains(base.comms.reply, "22 merit lost")
	assert_string_contains(base.comms.reply, "demoted to Ensign")
	assert_eq(_total(), 298, "once")


func test_the_tenth_is_rounded_up() -> void:
	_has(200, 1)
	ann = _shot_down(ann)
	assert_eq(_total(), 198)


func test_it_never_falls_below_0() -> void:
	_has(5, 5)
	assert_eq(merit.status_of(ann).at_risk, 5)
	ann = _shot_down(ann)
	assert_eq(_total(), 0)


func test_shot_down_just_after_docking_costs_nothing() -> void:
	_has(320, 0)
	ann = _shot_down(ann)
	assert_eq(_total(), 320)
	assert_eq(ann.rank_name(), "Lieutenant")


func test_demoted_to_the_starting_rank_they_have_no_earned_one() -> void:
	_has(25, 10)
	ann = _shot_down(ann)
	assert_eq(_total(), 14)
	assert_eq(ann.rank_name(), "Crewman")
	assert_eq(galaxy.state.promoted_rank(ann.get_player_id(), "Earthforce"), "")


func test_a_rank_not_earned_by_merit_is_never_lost() -> void:
	earthforce.starting_rank = "Ensign"
	ann.rank = 2
	merit.award(ann.get_player_id(), earthforce, 10)
	ann = _shot_down(ann)
	assert_eq(ann.rank_name(), "Ensign")


func test_who_dies_for_good_keeps_what_is_left() -> void:
	galaxy.spawns.rules.mode = RespawnRules.Mode.NONE
	_has(320, 20)
	var id := ann.get_player_id()
	ann.current_ship.destroy()
	var again := galaxy.spawns.enter_world(base, "Ann", earthforce, PEER, id)
	assert_eq(again.rank_name(), "Ensign")
	assert_eq(_total(again), 298)


# What clients know ------------------------------------------------------------

func test_a_player_is_told_their_own_merit() -> void:
	_has(30, 20)
	assert_eq(galaxy.purse.purse_of(ann).merit, {"faction": "Earthforce", "total": 30, "at_risk": 22,
			"rank": "Petty Officer", "next": "Ensign", "needs": 100})


func test_a_raider_under_cover_is_told_the_truth_and_nobody_else_is() -> void:
	var rae := _player("Rae", raiders, SHUTTLE)
	rae.current_ship.transponder.cover_faction_id = earthforce.faction_id
	rae.cover_faction_id = earthforce.faction_id
	_has(60, 0, rae)
	assert_eq(galaxy.purse.purse_of(rae).merit.rank, "Raider")
	assert_false(var_to_str(galaxy.purse.purse_of(ann)).contains("Raider"))
	assert_eq(rae.shown_rank, 0)


func test_the_hud_line() -> void:
	var m := {"faction": "Earthforce", "total": 34, "at_risk": 11, "rank": "Petty Officer", "next": "Ensign", "needs": 100}
	assert_eq(MeritLabel.text_for(m, false, 10), "+10 merit\nAt risk: 11 merit")
	assert_eq(MeritLabel.text_for(m, true, 0), "Petty Officer, 34 merit. Ensign at 100")
	assert_eq(MeritLabel.text_for({}, true, 0), "")
	m.total = 104
	assert_string_contains(MeritLabel.text_for(m, false, 0), "Dock to be promoted to Ensign")
	m.next = ""
	m.at_risk = 0
	assert_eq(MeritLabel.text_for(m, false, -22), "-22 merit")
	assert_eq(MeritLabel.text_for(m, false, 0), "")


func test_the_hud_shows_a_gain_for_a_while() -> void:
	var label: MeritLabel = autofree(MeritLabel.new())
	var m := {"faction": "Earthforce", "total": 34, "at_risk": 0, "rank": "Petty Officer", "next": "", "needs": 0}
	label.look(m, false, 10_000_000)
	assert_eq(label.text, "", "the first word of it is no gain")
	var more := m.duplicate()
	more.total = 36
	label.look(more, false, 11_000_000)
	more = more.duplicate()
	more.total = 46
	label.look(more, false, 12_000_000)
	assert_eq(label.text, "+12 merit")
	label.look(more, false, 12_000_000 + MeritLabel.SHOW_USEC + 1)
	assert_eq(label.text, "")
	label.look({"faction": "Raiders", "total": 500, "at_risk": 0, "rank": "Raider", "next": "", "needs": 0}, false, 20_000_000)
	assert_eq(label.text, "", "another faction's")


# Saves ------------------------------------------------------------------------

func _saved() -> WorldSave.Saved:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 0), OK)
	assert_eq(WorldSave.save(galaxy, store, 0), OK, "again over the same rows")
	var saved := WorldSave.load_from(store)
	store.close()
	return saved


func test_merit_is_saved_with_what_is_at_risk() -> void:
	_has(320, 20)
	var r: Merit.Record = _saved().merit[ann.get_player_id()]["Earthforce"]
	assert_eq([r.total, r.since_docking], [320, 20])


## Promoted before there was merit (format 23, slice 1): a row in player_ranks and no merit.
func test_an_earned_rank_from_before_merit_gets_what_it_takes() -> void:
	galaxy.state.promote(ann.get_player_id(), "Earthforce", "Petty Officer")
	galaxy.state.promote(99, "Raiders", "Raider")
	ann.rank = 1
	var saved := _saved()
	assert_eq(saved.merit, {} as Dictionary[int, Dictionary])
	galaxy.state.merit = saved.merit
	merit.world_loaded()
	assert_eq(_total(), 25)
	assert_eq(galaxy.state.merit[99]["Raiders"].total, 50, "who isn't in the world too")
	merit.award(ann.get_player_id(), earthforce, 10)
	ann = _shot_down(ann)
	assert_eq(_total(), 24)
	assert_eq(ann.rank_name(), "Crewman", "24 is below 25")


func test_more_merit_than_the_rank_takes_is_left_alone() -> void:
	_has(40, 5)
	merit.world_loaded()
	assert_eq(_total(), 40)
	assert_eq(_record().since_docking, 5)


func test_a_demotion_is_written_at_once() -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	galaxy.saver.store = store
	galaxy.scenario_id = &"b5:sandbox"
	galaxy.active_galaxy = true  # The saver journals only a whole, saved world.
	_has(25, 10)
	galaxy.saver.note_merit(ann)
	ann = _shot_down(ann)
	store.flush()
	assert_eq(store.query("SELECT * FROM player_ranks").size(), 0)
	var row: Dictionary = store.query("SELECT * FROM player_merit")[0]
	assert_eq([row.merit, row.since_docking], [14, 0])
	assert_eq((PlayerJournal.load_from(store)[0] as PlayerJournal.Entry).rank, 0)
	galaxy.saver.store = null
	store.close()


# Rules ------------------------------------------------------------------------

func test_the_sandboxs_numbers() -> void:
	var sandbox: Scenario = load(Content.path_of(&"b5:sandbox"))
	assert_eq(ScenarioLoader.validate(sandbox, Content.registry), PackedStringArray())
	var factions := ScenarioLoader.build_factions(sandbox)
	var ef := factions.find_by_name("Earthforce").merit_rules
	assert_eq(ef.ranks, {"Petty Officer": 25, "Ensign": 100, "Lieutenant": 300} as Dictionary[String, int])
	assert_eq([ef.waypoint, ef.waypoint_senior, ef.circuit, ef.circuit_senior, ef.small_craft, ef.capital,
			ef.guard_minute, ef.stolen_per_100_cr], [2, 1, 10, 5, 10, 100, 1, 0])
	assert_eq(ef.hyperspace_patrol_rank, "Petty Officer")
	var station := factions.find_by_name("Babylon 5").merit_rules  # Its players lead wings too (owner, 2026-12-30).
	assert_not_null(station)
	if station:
		assert_eq([station.ranks, station.senior_rank, station.hyperspace_patrol_rank],
				[ef.ranks, ef.senior_rank, ef.hyperspace_patrol_rank], "as Earthforce, whose ladder it has")
	var pirates := factions.find_by_name("Raiders").merit_rules
	assert_eq(pirates.ranks, {"Raider": 50, "Lieutenant": 300} as Dictionary[String, int], "Captain is closed")
	assert_eq(pirates.stolen_per_100_cr, 1)


func test_bad_rules_are_refused() -> void:
	var ladder := PackedStringArray(["Crewman", "Petty Officer", "Ensign"])
	var rules := MeritRules.new()
	rules.ranks.assign({"Petty Officer": 25, "Ensign": 100})
	assert_eq(rules.problems(ladder, 0), PackedStringArray())
	assert_eq(rules.problems(ladder, 1).size(), 1, "a rank they start at")
	rules.ranks["Ensign"] = 25
	assert_eq(rules.problems(ladder, 0).size(), 1, "no more than the rank before")
	rules.ranks.erase("Ensign")
	rules.senior_rank = "Admiral"
	rules.waypoint = -1
	assert_eq(rules.problems(ladder, 0).size(), 2)


func test_the_merit_rate_flag() -> void:
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server"])).merit_rate, 1.0)
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server", "--merit-rate=2.5"])).merit_rate, 2.5)
	var bad := LaunchOptions.parse(PackedStringArray(["--server", "--merit-rate=-1"]))
	assert_eq(bad.merit_rate, 1.0)
	assert_true("--merit-rate=-1" in bad.unknown)
