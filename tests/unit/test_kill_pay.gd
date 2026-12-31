extends GutTest
## Pay for destroying hostile ships (#76; owner 2026-12-24): 500 cr a small craft,
## 5,000 a capital ship, from the treasury of the shooter's top faction. Split by
## damage done: players are paid theirs, the NPCs' part is spent as their wage, and
## damage nobody could know was to a hostile (a cover not yet blown) goes unpaid.
## A treasury too short pays nobody. No limit on how often (owner).

const STARFURY := &"b5:aurora_starfury"
const RAIDER := &"b5:raider_fighter"
const SHUTTLE := &"b5:ea_shuttle_cargo"

var galaxy: Galaxy
var system: System
var ea: Faction
var earthforce: Faction
var raiders: Faction
var ann: Character
var bob: Character


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	earthforce = galaxy.factions.create("Earthforce", true)
	earthforce.parent_faction = ea
	raiders = galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	_ledger().open_with(Account.Owner.FACTION, ea.faction_id, 100_000)
	ann = _pilot("Ann", earthforce)


func _ledger() -> Ledger:
	return galaxy.state.economy.ledger


func _treasury(of := ea) -> int:
	return galaxy.state.economy.treasury(of).balance


func _wallet(who: Character) -> int:
	return galaxy.state.economy.wallet_of(who).balance


func _ship(content_id: StringName, side: Faction) -> Ship:
	var ship: Ship = Content.instantiate(content_id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.position = Vector3(0, 0, 20_000 * ship.ship_id)
	system.add_ship(ship)
	ship.faction_id = side.faction_id
	return ship


## A pilot in a ship of their own: a player, or an NPC.
func _pilot(who: String, side: Faction, player := true, content_id := STARFURY) -> Character:
	var player_id := 0
	if player:
		var players: Players = galaxy.get_node("Players")
		players.check_player(who, "pw", multiplayer.get_unique_id())
		player_id = (players.get_node(who) as Player).player_id
	var ship := _ship(content_id, side)
	var c: Character = ship.spawn_crew(Character.pilot_data(who, side.faction_id,
			multiplayer.get_unique_id() if player else 0, galaxy.ids.next_pilot(), player_id, 0))
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


## A shot of [param by]'s hits [param target] for [param damage], as ShotField has it.
func _hit(target: Ship, by: Character, damage: float) -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, damage, by.current_ship if by else null)
	shot.sign(by)
	target.take_shot(damage, shot)


func test_a_destroyed_raider_pays_from_the_top_factions_treasury() -> void:
	var raider := _ship(RAIDER, raiders)
	_hit(raider, ann, 20)
	assert_eq(_wallet(ann), 0, "only once it is destroyed")
	_hit(raider, ann, 1000)
	assert_eq(_wallet(ann), 500)
	assert_eq(_treasury(), 99_500, "the Earth Alliance's, not Earthforce's")
	assert_string_contains(ann.current_ship.comms.reply, "500 cr")
	assert_string_contains(ann.current_ship.comms.reply, "Earth Alliance")


func test_a_capital_ship_pays_more() -> void:
	_hit(_ship(&"b5:raider_carrier", raiders), ann, 5000)
	assert_eq(_wallet(ann), 5000)


func test_players_split_by_damage_done() -> void:
	bob = _pilot("Bob", ea)
	var raider := _ship(RAIDER, raiders)  # 50 hull.
	_hit(raider, ann, 20)
	_hit(raider, bob, 900)  # 30 of it counts: the rest hits nothing.
	assert_eq(_wallet(ann), 200)
	assert_eq(_wallet(bob), 300)
	assert_string_contains(ann.current_ship.comms.reply, "40%")


func test_an_npcs_part_is_spent_as_its_wage() -> void:
	var npc := _pilot("Npc", earthforce, false)
	var raider := _ship(RAIDER, raiders)
	_hit(raider, npc, 30)
	_hit(raider, ann, 20)
	assert_eq(_wallet(ann), 200)
	assert_eq(_wallet(npc), 0)
	assert_eq(_treasury(), 99_500, "it leaves the treasury all the same")


func test_a_treasury_too_short_pays_nobody_and_says_so() -> void:
	_ledger().sink(galaxy.state.economy.treasury(ea), 99_600, "test")
	bob = _pilot("Bob", ea)
	var raider := _ship(RAIDER, raiders)
	_hit(raider, ann, 20)
	_hit(raider, bob, 30)
	assert_eq(_wallet(ann) + _wallet(bob), 0)
	assert_eq(_treasury(), 400)
	assert_string_contains(ann.current_ship.comms.reply, "can't pay")


func test_a_side_with_no_money_pays_nothing_and_says_nothing() -> void:
	var raider := _pilot("Rae", raiders, true, RAIDER)
	_hit(_ship(STARFURY, ea), raider, 5000)
	assert_eq(_wallet(raider), 0)
	assert_eq(raider.current_ship.comms.reply, "")


func test_only_hostiles_pay() -> void:
	_hit(_ship(STARFURY, ea), ann, 5000)
	_hit(_ship(SHUTTLE, galaxy.factions.create("Traders")), ann, 5000)
	assert_eq(_wallet(ann), 0)


func test_hits_before_the_cover_is_blown_go_unpaid() -> void:
	var spy := _ship(SHUTTLE, raiders)  # 200 hull.
	spy.transponder.cover_faction_id = ea.faction_id
	_hit(spy, ann, 150)
	spy.transponder.blow("test")
	_hit(spy, ann, 50)
	assert_eq(_wallet(ann), 125, "a quarter of the damage was to a known hostile")


func test_a_disguised_ship_destroyed_pays_nothing() -> void:
	var spy := _ship(SHUTTLE, raiders)
	spy.transponder.cover_faction_id = ea.faction_id
	_hit(spy, ann, 5000)
	assert_eq(_wallet(ann), 0)


func test_damage_nobody_did_goes_unpaid() -> void:
	var raider := _ship(RAIDER, raiders)
	_hit(raider, ann, 20)
	raider.destroy()  # It flew into a vortex's wall with 30 of its 50 hull left.
	assert_eq(_wallet(ann), 200)


func test_the_same_player_shot_down_again_pays_again() -> void:
	for i in 3:
		_hit(_pilot("Rae", raiders, true, RAIDER).current_ship, ann, 1000)
	assert_eq(_wallet(ann), 1500, "no limit (owner)")


func test_a_gunner_killed_before_the_shot_lands_is_still_paid() -> void:
	var raider := _ship(RAIDER, raiders)
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, 1000, ann.current_ship)
	shot.sign(ann)
	var player_id := ann.get_player_id()
	ann.current_ship.free()
	raider.take_shot(1000, shot)
	assert_eq(_ledger().account(Account.Owner.PLAYER, player_id).balance, 500)


func test_an_invulnerable_ship_remembers_no_damage() -> void:
	var raider := _ship(RAIDER, raiders)
	raider.invulnerable = true
	_hit(raider, ann, 1000)
	raider.destroy()
	assert_eq(_wallet(ann), 0)


func test_damage_follows_a_ship_through_a_jump() -> void:
	var there: System = preload("res://systems/system_template.tscn").instantiate()
	there.name = "there"
	galaxy.zones.add_system(there)
	var raider := _ship(RAIDER, raiders)
	_hit(raider, ann, 20)
	var moved := ZoneTransfer.move(raider, there, Transform3D(), Vector3.ZERO, Vector3.ZERO)
	assert_eq(_wallet(ann), 0, "gone from here is not destroyed")
	_hit(moved, null, 1000)
	assert_eq(_wallet(ann), 200)


func test_a_sole_killer_gets_all_of_it_whatever_the_damage() -> void:
	var raider := _ship(RAIDER, raiders)
	raider.damage_log.total = 8.7 + 8.7 + 8.7  # 500 x this / this is 499.99999999999994.
	var part := DamageLog.Part.new()
	part.player_id = ann.get_player_id()
	part.side = ea
	part.dealt = raider.damage_log.total
	raider.damage_log.parts["ann"] = part
	raider.health = 0
	assert_eq(_wallet(ann), 500)


func test_docking_a_capital_ship_starts_afresh() -> void:
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	station.ship_id = galaxy.ids.next_ship()
	system.add_station(station)
	station.faction_id = raiders.faction_id
	var ship := _ship(&"b5:hyperion", raiders)
	_hit(ship, ann, 900)
	ship.docking.dock_at(DockingPolicy.capital_docks_of(station)[0], 0)
	bob = _pilot("Bob", ea)
	_hit(ship, bob, 5000)
	assert_eq(_wallet(ann), 0)
	assert_eq(_wallet(bob), 5000)


## The trigger held for a tick, through the input path every pilot and gunner uses.
func _fire(who: Character) -> Shot:
	who.inputs.fire_primary = true
	who._apply_input(0.0, 1000)
	var shots := system.shots.all()
	assert_gt(shots.size(), 0, "fired")
	return shots[0] if not shots.is_empty() else null


func test_a_pilots_shot_is_signed() -> void:
	var shot := _fire(ann)
	assert_eq(shot.player_id, ann.get_player_id())
	assert_eq(shot.side, earthforce)


func test_a_turret_gunners_shot_is_signed() -> void:
	var ship := _ship(&"b5:hyperion", ea)
	bob = _pilot("Bob", ea)
	var gunner := ship.spawn_crew(bob.serialize())
	bob.current_ship.free()
	if gunner.current_console:
		gunner.current_console.vacate(gunner)
	var console: Console = ship.get_node("Consoles/Turret1")
	assert_true(console.occupy(gunner))
	(console.get_capability(TurretCapability) as TurretCapability)._bind_weapons()  # Its ship's tick does this.
	assert_eq(_fire(gunner).player_id, gunner.get_player_id())


func test_the_ai_flying_for_an_absent_player_earns_a_wage() -> void:
	ann.ai_flies = true
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, 1.0, ann.current_ship)
	shot.sign(ann)
	assert_eq(shot.player_id, 0)
	assert_eq(shot.side, earthforce)
