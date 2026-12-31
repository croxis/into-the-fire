class_name EscortPay
extends Node
## Server: pay for guarding a cargo ship (#76; owner, 2026-12-24). A child of Galaxy
## (Galaxy.escort_pay); tests drive it with check().
##
## - What counts: a player flying a small craft within RANGE of an NPC shuttle of their
##   side (their true one: a cover earns nothing) that is out on a CARGO_RUN, in
##   hyperspace too. No order to accept. Two shuttles at once: the nearest one's.
## - Pay: PER_MINUTE a whole minute, MAX_MINUTES a trip at most, when the shuttle docks,
##   wherever the player is by then. Destroyed first: nothing. Each guard is paid in full.
## - Merit (Merit): their faction's for each of those minutes, then too, also when the treasury
##   can't pay. A guard shot down loses that of the minutes until then, as all merit they
##   haven't docked with; the pay stays theirs.
## - Only NPC shuttles: two friends could fly to and fro for the pay.
## - Not saved: a server that stops loses the minutes of trips under way, as with
##   patrol shifts.

## As far as an NPC escort may go from its charge.
const RANGE := EscortDuty.LEASH
const PER_MINUTE := 50
const MAX_MINUTES := 20
## How often it looks, in ticks.
const CHECK_TICKS := 60

var _galaxy: Galaxy
var _guards: Dictionary[int, Dictionary] = {}  # Shuttle's ship ID -> player ID -> Guard.
var _last_check := -CHECK_TICKS


class Guard:
	var ticks := 0  # Beside it.
	var no_merit := 0  # The minutes of those that earn none: shot down since.
	var faction: Faction


func _init(galaxy: Galaxy) -> void:
	name = "EscortPay"
	_galaxy = galaxy


func _process(_delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and _galaxy.has_world() \
			and NetworkTime.tick - _last_check >= CHECK_TICKS:
		_last_check = NetworkTime.tick
		check()


## Counts CHECK_TICKS more for everyone beside a shuttle now.
func check() -> void:
	var on_run := {}
	for o in _galaxy.state.objectives.all():
		if o.type == Objective.Type.CARGO_RUN and not o.is_closed() and int(o.params.get("craft_id", 0)) != 0:
			on_run[int(o.params.craft_id)] = true
	for id: int in _guards.keys():
		if not on_run.has(id):
			_guards.erase(id)
	if on_run.is_empty():
		return
	for system in _galaxy.zones.systems():
		var ships := system.get_ships().filter(func(s: Ship) -> bool: return not s.is_queued_for_deletion())
		var shuttles := ships.filter(func(s: Ship) -> bool: return on_run.has(s.ship_id))
		if shuttles.is_empty():
			continue
		for ship: Ship in ships:
			var who := _guard_in(ship)
			var charge := _nearest(shuttles, ship) if who else null
			if charge:
				_count(charge, who)


## [param ship] docked, still with its ID (DockingPolicy.bring_aboard): its guards are paid.
func docked(ship: Ship) -> void:
	var guards: Dictionary = _guards.get(ship.ship_id, {})
	_guards.erase(ship.ship_id)
	if guards.is_empty() or ship.faction == null:
		return
	var side := ship.faction.top_faction
	var ledger := _galaxy.state.economy.ledger
	var treasury := SidePay.treasury(_galaxy, side)
	for player_id: int in guards:
		var guard: Guard = guards[player_id]
		var minutes := _minutes(guard.ticks)
		if guard.faction and guard.faction.merit_rules:
			_galaxy.merit.award(player_id, guard.faction,
					(minutes - guard.no_merit) * guard.faction.merit_rules.guard_minute)
		var pay := minutes * PER_MINUTE
		if pay == 0:
			continue
		if ledger.transfer(treasury, ledger.account(Account.Owner.PLAYER, player_id), pay, "guarded a cargo ship"):
			SidePay.tell(_galaxy, player_id, "%s docked safely: %d cr from %s for %d min beside it" % [
					ship.name, pay, side.resource_name, minutes])
		else:
			Log.log([side.resource_name, " can't pay ", pay, " cr for guarding ", ship.name], Log.MessageType.WARNING)
			SidePay.tell(_galaxy, player_id, "%s docked safely, but %s can't pay your %d cr" % [
					ship.name, side.resource_name, pay])


## [param object] was destroyed (Ship.destroyed): nobody guarding it is paid.
func lost(object: SpaceObject) -> void:
	var guards: Dictionary = _guards.get(object.ship_id, {})
	_guards.erase(object.ship_id)
	for player_id: int in guards:
		if _minutes(guards[player_id].ticks) > 0:
			SidePay.tell(_galaxy, player_id, "%s was destroyed: no pay for guarding it" % object.name)


## Player [param player_id]'s ship was destroyed.
func guard_lost(player_id: int) -> void:
	for guards: Dictionary in _guards.values():
		if guards.has(player_id):
			guards[player_id].no_merit = _minutes(guards[player_id].ticks)


## The world ended: its shuttles went with it.
func forget_world() -> void:
	_guards.clear()
	_last_check = -CHECK_TICKS  # The next world may count from 0 again.


func _count(charge: Ship, who: Character) -> void:
	var guards: Dictionary = _guards.get_or_add(charge.ship_id, {})
	if not guards.has(who.get_player_id()):
		guards[who.get_player_id()] = Guard.new()
	var guard: Guard = guards[who.get_player_id()]
	var before := guard.ticks
	guard.ticks += CHECK_TICKS
	guard.faction = who.faction
	if _minutes(before) == 0 and _minutes(before + CHECK_TICKS) == 1:
		SidePay.tell(_galaxy, who.get_player_id(), "Guarding %s: %d cr a minute once it docks safely" % [
				charge.name, PER_MINUTE])


static func _minutes(ticks: int) -> int:
	return mini(ticks / (60 * NetworkTime.tickrate), MAX_MINUTES)


## The connected player flying [param ship], a small craft, or null.
static func _guard_in(ship: Ship) -> Character:
	if ship.is_capital or ship.is_station or ship.faction == null:
		return null
	for c in ship.get_crew():
		if c.is_player() and c.player_connected and DockingPolicy.piloted_by(c) == ship:
			return c
	return null


## The nearest of [param shuttles] to [param ship] that is of its side and within RANGE, or null.
static func _nearest(shuttles: Array, ship: Ship) -> Ship:
	var best: Ship = null
	var best_distance := RANGE
	for shuttle: Ship in shuttles:
		var d := ship.global_position.distance_to(shuttle.global_position)
		if shuttle != ship and shuttle.faction and shuttle.faction.top_faction == ship.faction.top_faction \
				and d <= best_distance:
			best = shuttle
			best_distance = d
	return best
