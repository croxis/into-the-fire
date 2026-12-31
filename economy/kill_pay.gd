class_name KillPay
extends RefCounted
## Server: pay for destroying a hostile ship (#76; owner, 2026-12-24). No state: who did
## what damage is on the ship (DamageLog).
##
## The reward is split by damage done. Players are paid theirs, by player ID, so also one
## who has died since. The NPCs' part is spent (Ledger.sink), their wage, as with patrols.
## Damage to a ship not known to be hostile, and hull it still had (it flew into a
## vortex), is nobody's: that part stays in the treasury.
##
## Players' merit for it (Merit) is split the same way, in fractions, and doesn't depend on
## the treasury: Raiders, whose side pays nothing, earn it too.
##
## No limit on how often the same player's ship pays (owner): losing ship after ship is
## to cost a Raider their standing with the Raiders one day, instead.

const SMALL_CRAFT := 500
## A capital ship or station.
const CAPITAL := 5000


static func reward_for(ship: Ship) -> int:
	return CAPITAL if ship.is_capital or ship.is_station else SMALL_CRAFT


## [param object], a ship, was destroyed (Ship.destroyed).
static func on_destroyed(object: SpaceObject) -> void:
	var ship := object as Ship
	if ship == null or ship.galaxy == null:
		return
	var sides := {}
	for part: DamageLog.Part in ship.damage_log.parts.values():
		sides.get_or_add(part.side, []).append(part)
		_give_merit(ship, part)
	for side: Faction in sides:
		_pay(ship, side, sides[side])


static func _give_merit(ship: Ship, part: DamageLog.Part) -> void:
	var rules := part.faction.merit_rules if part.faction else null
	if rules:
		var worth := rules.capital if ship.is_capital or ship.is_station else rules.small_craft
		ship.galaxy.merit.award(part.player_id, part.faction, worth * part.dealt / _whole(ship))


## All the hull the reward is split over: what was shot away, and what it still had.
static func _whole(ship: Ship) -> float:
	return ship.damage_log.total + maxf(ship.health, 0.0)


static func _pay(ship: Ship, side: Faction, parts: Array) -> void:
	var galaxy := ship.galaxy
	var ledger := galaxy.state.economy.ledger
	var treasury := SidePay.treasury(galaxy, side)
	if treasury.balance == 0:
		return  # A side without money offers no pay (SidePay).
	var reward := reward_for(ship)
	var whole := _whole(ship)
	var due := 0
	for part: DamageLog.Part in parts:
		due += _share(reward, part, whole)
	var short := treasury.balance < due
	if short:
		Log.log([side.resource_name, " can't pay ", due, " cr for destroying ", ship.name], Log.MessageType.WARNING)
	for part: DamageLog.Part in parts:
		var share := _share(reward, part, whole)
		if share == 0:
			continue
		if part.player_id == 0:
			if not short:
				ledger.sink(treasury, share, "combat wage")
			continue
		if short:
			SidePay.tell(galaxy, part.player_id, "%s destroyed, but %s can't pay your %d cr" % [
					ship.name, side.resource_name, share])
			continue
		ledger.transfer(treasury, ledger.account(Account.Owner.PLAYER, part.player_id), share, "destroyed a hostile")
		SidePay.tell(galaxy, part.player_id, "%s destroyed: %d cr from %s for %d%% of the damage" % [
				ship.name, share, side.resource_name, roundi(100.0 * part.dealt / whole)])


static func _share(reward: int, part: DamageLog.Part, whole: float) -> int:
	return floori(reward * (part.dealt / whole) + 0.000001)  # All of it, not 499.99999.
