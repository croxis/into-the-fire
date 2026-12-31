class_name ShipSales
extends RefCounted
## Buying and selling small ships at stations (economy slice 7c, #35; owner
## 2026-12-22). Server; a player seated at a station's ship vendor asks through
## ShipVendorCapability (request_buy_ship, request_sell_ship).
##
## - For sale: the ships a station's hangars hold as its own stock (owned by
##   its faction, based there, assigned to nobody: ShipStorage.ownership_of),
##   above the minimum it keeps of each type (Ship.keep_in_stock, from the
##   scenario's ScenarioShip.keep_in_stock): whatever its hangars take. Price:
##   the type's hull_price (HangarUpkeep.replacement_price). Stations, and
##   ships that say so (Ship.sells_ships: the Raider carrier, which has no
##   station; owner 2026-12-22), these to their own side only. Never in an
##   arena (unlimited craft: nothing to buy).
## - Buying: a player aboard, not hostile to the station's side, pays the
##   station's operating fund from their wallet (the ship becomes theirs,
##   ShipOwnership.for_owner: a player's in every life) or their faction's budget (the faction's,
##   assigned to the buyer: Economy.may_spend first, so a spend needing the leader's approval is
##   refused rather than left waiting). The best-kept ship of that type goes,
##   and stays in its hangar.
## - Selling back: a player's own private ship kept at this station, for
##   SELL_BACK of its price times its condition (ShipLaunch.condition_of: its
##   hull), from the station's fund, whole or not at all. The station's stock
##   again (its faction's, based there), for sale above the minimum. A hacked
##   transponder stays fitted, for its next owner (owner, 2026-12-22). The station buys the
##   cargo aboard with it, and a ship with cargo it won't buy is refused (owner, 2026-12-28).

const SELL_BACK := 0.75


## What [param station] sells: [{content_id, available, price}] by content ID.
static func offers(station: Ship) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _sells(station):
		return out
	var stock := {}
	for r in _stock(station):
		stock[r.content_id] = stock.get(r.content_id, 0) + 1
	var ids := stock.keys()
	ids.sort()
	for id: StringName in ids:
		# Those away on cargo runs are kept ones, so the extra ones stay for sale (#63).
		var available: int = stock[id] - maxi(int(station.keep_in_stock.get(id, 0)) - CargoRun.away_from(station, id), 0)
		if available > 0:
			out.append({"content_id": id, "available": available, "price": HangarUpkeep.replacement_price(id)})
	return out


## What [param record] fetches sold back: SELL_BACK of its price, times its condition.
static func sell_price(record: ObjectRecord) -> int:
	return floori(HangarUpkeep.replacement_price(record.content_id) * SELL_BACK * ShipLaunch.condition_of(record))


## What [param station] pays for its stored ship [param record_id] sold back; 0
## when it holds none such.
static func price_of(station: Ship, record_id: int) -> int:
	var record := _record(station, record_id)
	return sell_price(record) if record else 0


## Server: [param who]'s own ships kept at [param station], which it would buy
## back, as plain rows for their client: {id, content_id, condition, hangar
## (as ShipLaunch.choices_for), sell_price}. None where nothing is sold.
static func own_ships(station: Ship, who: Character) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _sells(station):
		return out
	ShipStorage.number_stored([station] as Array[SpaceObject], station.galaxy.ids)
	for hangar in ShipStorage.all_of(station):
		for record in hangar.stored():
			if _theirs(record, who):
				out.append({"id": record.object_id, "content_id": String(record.content_id),
						"condition": ShipLaunch.condition_of(record), "hangar": hangar.display_name(),
						"sell_price": sell_price(record)})
	return out


## Server: [param who] buys a [param content_id] from [param station], from
## their faction's budget if [param for_faction], else their wallet. Why not, or "".
static func buy(station: Ship, who: Character, content_id: StringName, for_faction: bool) -> String:
	var why := _refusal(station, who)
	if why:
		return why
	var available := 0
	for offer in offers(station):
		if offer.content_id == content_id:
			available = offer.available
	if available <= 0:
		return "none for sale"
	var record := _best_of(station, content_id)
	if record.object_id == 0:
		record.object_id = station.galaxy.ids.next_ship()  # Stock has none until saved or flown (number_stored).
	var price := HangarUpkeep.replacement_price(content_id)
	var economy := station.galaxy.state.economy
	var fund := economy.ledger.account(Account.Owner.STATION, station.ship_id, Account.FUND_OPERATING)
	var reason := "bought %s" % content_id
	if for_faction:
		match economy.may_spend(who, price):
			Economy.Spend.NEEDS_APPROVAL:
				return "over what you may spend without your leader's approval"
			Economy.Spend.SPENT:
				pass
			Economy.Spend.REFUSED_FUNDS:
				return "not enough in the faction's treasury"
			_:
				return "you may not spend your faction's money"
		if economy.spend(who, fund, price, reason) != Economy.Spend.SPENT:
			return "you may not spend your faction's money"
		CargoPayers.clear_for(station, record, null)  # Whoever left cargo in it is paid.
		# Assigned to the buyer: station stock is assigned to nobody, so this one
		# never counts as the station's again, even once its first launch bases
		# it here (ShipLaunch). The faction may reassign it.
		record.ownership = ShipOwnership.for_faction(who.faction_id)
		record.ownership.assigned_pilot_id = who.pilot_id
	else:
		if not economy.ledger.transfer(economy.wallet_of(who), fund, price, reason):
			return "not enough money"
		CargoPayers.clear_for(station, record, null)  # Whoever left cargo in it is paid.
		record.ownership = ShipOwnership.for_owner(who)
	if record.cargo:  # What the station could not take goes with the ship, as its own cargo does.
		var cargo := StoredHold.hold_of(record, CargoPayers.owner_by(record.ownership, station.galaxy))
		for good_id in cargo.goods():
			cargo.give(good_id, func(_lot: CargoLot) -> bool: return true, cargo.payer)
		StoredHold.write_back(record, cargo)
	Log.log([who.name, " bought a ", content_id, " at ", station.name, " for ", price,
			" (faction)" if for_faction else ""], Log.MessageType.INFO)
	return ""


## Server: [param who] sells their own ship [param record_id], kept at
## [param station], back to it. Why not, or "".
static func sell(station: Ship, who: Character, record_id: int) -> String:
	var why := _refusal(station, who)
	if why:
		return why
	var record := _record(station, record_id)
	if record == null:
		return "not here"
	if not _theirs(record, who):
		return "not yours"
	var price := sell_price(record)
	var economy := station.galaxy.state.economy
	var fund := economy.ledger.account(Account.Owner.STATION, station.ship_id, Account.FUND_OPERATING)
	var cargo := StoredHold.hold_of(record, CargoPayers.wallet_payer(who))
	var market := station.get_component(Market) as Market
	if not cargo.goods().is_empty():
		why = market.why_not_all(cargo, price) if market else "it buys no cargo"
		if why:
			cargo.free()
			return "sell its cargo first: %s" % why
	if not economy.ledger.transfer(fund, economy.wallet_of(who), price, "sold %s" % record.content_id):
		cargo.free()
		return "the station can't pay"
	if not cargo.goods().is_empty():
		market.buy_left(cargo, func(_lot: CargoLot) -> bool: return true)
	StoredHold.write_back(record, cargo)
	record.ownership = ShipOwnership.for_faction(station.faction_id, station.ship_id)
	Log.log([who.name, " sold ", record.content_id, " #", record_id, " to ", station.name, " for ", price],
			Log.MessageType.INFO)
	return ""


static func _record(station: Ship, record_id: int) -> ObjectRecord:
	if record_id == 0:
		return null
	for hangar in ShipStorage.all_of(station):
		for r in hangar.stored():
			if r.object_id == record_id:
				return r
	return null


static func _theirs(record: ObjectRecord, who: Character) -> bool:
	return record.ownership != null and record.ownership.owned_by(who)


static func _sells(station: Ship) -> bool:
	return station != null and (station.is_station or station.sells_ships) and station.galaxy != null \
			and not RespawnRules.unlimited_for(station)


static func _refusal(station: Ship, who: Character) -> String:
	if not _sells(station):
		return "no sales here"
	if who == null or who.current_ship != station:
		return "not aboard"
	if not station.is_station and (who.faction == null or station.faction == null \
			or who.faction.top_faction != station.faction.top_faction):
		return "it sells to its own side only"
	if Hostility.attacks(station.faction, who.faction_to(station.faction), station):
		return "hostile"
	return ""


## The records [param station]'s hangars hold as its own stock.
static func _stock(station: Ship) -> Array[ObjectRecord]:
	var out: Array[ObjectRecord] = []
	for hangar in ShipStorage.all_of(station):
		for r in hangar.stored():
			var o := hangar.ownership_of(r)
			if not o.is_private() and o.owner_faction_id == station.faction_id and o.home_id == station.ship_id \
					and o.assigned_pilot_id == 0:
				out.append(r)
	return out


## The best-kept of [param station]'s stock of [param content_id].
static func _best_of(station: Ship, content_id: StringName) -> ObjectRecord:
	var best: ObjectRecord = null
	for r in _stock(station):
		if r.content_id == content_id and (best == null or ShipLaunch.condition_of(r) > ShipLaunch.condition_of(best)):
			best = r
	return best
