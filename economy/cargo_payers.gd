class_name CargoPayers
extends RefCounted
## Server: whose the cargo in a hold is, and who may sell it (#97). Functions only.
## The rules for players are in documentation/trading_shares.md.


## The payer that stands for the owner of [param object]: what its unlisted cargo is
## (CargoHold.settle). A station's own stock is the station's.
static func owner_of(object: SpaceObject) -> CargoLot:
	var ship := object as Ship
	if ship == null:
		return CargoLot.of(CargoLot.Payer.FACTION, object.faction_id if object else 0)
	if ship.is_station:
		return CargoLot.of(CargoLot.Payer.STATION, ship.ship_id)
	return owner_by(ShipOwnership.resolve(ship.ownership, ship.faction_id), ship.galaxy)


## The payer that stands for whoever owns a ship by [param ownership]: a player, an NPC,
## the station it is stock of (ShipSales: its faction's, based there, nobody's in
## particular), or a faction.
static func owner_by(ownership: ShipOwnership, galaxy: Galaxy) -> CargoLot:
	if ownership.owner_player_id != 0:
		return CargoLot.of(CargoLot.Payer.PLAYER, ownership.owner_player_id)
	if ownership.owner_pilot_id != 0:
		return CargoLot.of(CargoLot.Payer.PILOT, ownership.owner_pilot_id)
	if ownership.home_id != 0 and ownership.assigned_pilot_id == 0:
		var home := station_by_id(galaxy, ownership.home_id)
		if home and home.faction_id == ownership.owner_faction_id:
			return CargoLot.of(CargoLot.Payer.STATION, home.ship_id)
	return CargoLot.of(CargoLot.Payer.FACTION, ownership.owner_faction_id)


## Who pays when [param who] buys with their own money.
static func wallet_payer(who: Character) -> CargoLot:
	return CargoLot.of(CargoLot.Payer.PLAYER, who.get_player_id()) if who.is_player() \
			else CargoLot.of(CargoLot.Payer.PILOT, who.pilot_id)


## Who pays when [param who] buys with their faction's money.
static func faction_payer(who: Character) -> CargoLot:
	return CargoLot.of(CargoLot.Payer.FACTION, who.faction_id, who.get_player_id() if who.is_player() else 0)


## Whether [param who] bought [param lot] with their own money.
static func is_own(lot: CargoLot, who: Character) -> bool:
	return who != null and lot.payer_id != 0 and lot.paid_by(wallet_payer(who))


## Whether [param lot] is [param who]'s faction's: its own, or one of its stations'.
static func is_factions(lot: CargoLot, who: Character) -> bool:
	if who == null or who.faction_id == FactionRegistry.NO_FACTION:
		return false
	if lot.payer == CargoLot.Payer.FACTION:
		return lot.payer_id == who.faction_id
	if lot.payer != CargoLot.Payer.STATION:
		return false
	var station := station_by_id(Galaxy.find_for(who), lot.payer_id)
	return station != null and station.faction_id == who.faction_id


## Whether [param who] may sell [param lot]: their own or their faction's, never another player's.
static func may_sell(lot: CargoLot, who: Character) -> bool:
	return is_own(lot, who) or is_factions(lot, who)


## The account that paid for [param lot], and gets the money when it is sold; null for nobody's.
static func account_of(lot: CargoLot, economy: Economy) -> Account:
	if lot.payer_id == 0:
		return null
	match lot.payer:
		CargoLot.Payer.PLAYER:
			return economy.ledger.account(Account.Owner.PLAYER, lot.payer_id)
		CargoLot.Payer.PILOT:
			return economy.ledger.account(Account.Owner.CHARACTER, lot.payer_id)
		CargoLot.Payer.STATION:
			return economy.ledger.account(Account.Owner.STATION, lot.payer_id, Account.FUND_OPERATING)
	return economy.ledger.account(Account.Owner.FACTION, lot.payer_id)


## [param taker] takes ship [param record], kept at [param station]: cargo aboard that is
## neither theirs to sell nor the ship's owner's (an NPC, or null for a sale: only the owner's
## stays, as an NPC's run sells nothing else) is bought by the station, and what it can't
## buy becomes the owner's, at what it cost (owner, 2026-12-27). A private ship's stays as it is.
static func clear_for(station: Ship, record: ObjectRecord, taker: Character) -> void:
	if record.cargo == null or record.cargo.lots.is_empty():
		return
	var ownership := StoredHold.ownership_of(station, record)
	if ownership.is_private():
		return
	var owner := owner_by(ownership, station.galaxy)
	var left := func(lot: CargoLot) -> bool:
		# A run's goods are its station's, whoever's ship that is and whoever flies it.
		return not (lot.paid_by(owner) or (taker != null and taker.is_player() and may_sell(lot, taker))
				or (lot.payer == CargoLot.Payer.STATION and lot.payer_id == ownership.home_id))
	if not record.cargo.lots.any(left):
		return
	var cargo := StoredHold.hold_of(record, owner)
	var market := station.get_component(Market) as Market
	if market:
		market.buy_left(cargo, left)
	for good_id in cargo.goods():
		if owner.payer == CargoLot.Payer.STATION and owner.payer_id == station.ship_id:
			var room := mini(cargo.units_of(good_id, left), station.cargo.units_that_fit(good_id))
			for lot in cargo.take(good_id, room, left):  # Its own now: into its store.
				station.cargo.add(good_id, lot.units)
		cargo.give(good_id, left, owner)
	StoredHold.write_back(record, cargo)


## A hold as [param record]'s, kept at [param station], will be once clear_for has run for an NPC:
## to plan a run with. The caller frees it.
static func cleared_hold(station: Ship, record: ObjectRecord) -> CargoHold:
	var owner := owner_by(StoredHold.ownership_of(station, record), station.galaxy)
	var cargo := StoredHold.hold_of(record, owner)
	for good_id in cargo.goods():
		cargo.take(good_id, cargo.units(good_id), func(lot: CargoLot) -> bool: return not lot.paid_by(owner))
	return cargo


## The payer whose account is [param account]: a faction's treasury or a station's fund (NPC runs).
static func payer_with(account: Account) -> CargoLot:
	return CargoLot.of(CargoLot.Payer.STATION if account.owner_kind == Account.Owner.STATION \
			else CargoLot.Payer.FACTION, account.owner_id)


## Credits of faction money tied up in cargo now, wherever it is: Economy.tied_key ->
## credits. What is lost is in no hold, so it stops counting here (Economy.run_period).
static func tied_up(galaxy: Galaxy) -> Dictionary:
	var out := {}
	var count := func(lots: Array[CargoLot]) -> void:
		for lot in lots:
			if lot.payer == CargoLot.Payer.FACTION and lot.buyer_id != 0:
				var key := galaxy.state.economy.tied_key(lot.payer_id, lot.buyer_id)
				out[key] = out.get(key, 0) + lot.paid
	for system in galaxy.zones.systems():
		for object: SpaceObject in system.get_objects():
			if object.is_queued_for_deletion():
				continue
			count.call(object.cargo.lots())
			for hangar in ShipStorage.all_of(object):
				for record in hangar.stored():
					if record.cargo:
						count.call(record.cargo.lots)
	return out


## The station with object ID [param id] in any system, or null.
static func station_by_id(galaxy: Galaxy, id: int) -> Ship:
	if galaxy == null or id == 0:
		return null
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.ship_id == id and ship.is_station and not ship.is_queued_for_deletion():
				return ship
	return null
