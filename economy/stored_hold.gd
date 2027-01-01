class_name StoredHold
extends RefCounted
## Server: trading with the hold of a small ship kept in a hangar (hangars slice
## 6, #49). A stored ship is only a record (ObjectRecord, in a ShipStorage), with
## no node and no helm, so a player aboard its station trades for it: Market.trade
## with its ID. Functions only, no state.
##
## The record is the only copy of the ship while it is stored, so a trade and a
## launch never both get its goods: both run whole on the server's main thread,
## within one call each (no await), and each finds the record afresh by ID. A
## trade changes the record; a launch builds the ship from the record and takes
## it out of the hangar in the same call (ShipLaunch.launch), so a launch waiting
## for a bay leaves with whatever the record holds when it goes, and a trade
## after that finds no such ship. No lock is needed, and none could be forgotten.
##
## Saves: the record's cargo is saved with the hangar (format 8), in the same
## transaction as the money (EconomySave), and a trade is never journalled:
## after a crash both come back as the last save had them, together.

## A stored hold smaller than this is no trader's (a Starfury's half cubic metre):
## it is left off the trade screen's list. A ship with cargo aboard is listed
## anyway, so nothing is stranded.
const MIN_LISTED_M3 := 1.0
## A smaller hold than this is no cargo ship's: fighters carry a little (the raider fighter 5 m³)
## and are still launched, assigned and raided with as fighters. The smallest shuttle holds 1,000.
const CARGO_SHIP_M3 := 10.0


## The stored ship [param craft_id] at [param station] that [param trader] may
## trade with: {"hangar": ShipStorage, "record": ObjectRecord}, or {"why":
## String}. Checked on every trade: the trader is aboard the station, the ship is
## kept in one of its hangars now, and the trader may use it (AccessRules, by the
## rules a launch is checked by: ShipLaunch.craft_refusal). The ID is whatever a
## client sent: only ever compared, never trusted.
static func find(station: SpaceObject, trader: Character, craft_id: int) -> Dictionary:
	if trader == null or trader.is_queued_for_deletion() or trader.current_ship != station:
		return {"why": "not aboard"}
	if craft_id <= 0:
		return {"why": "no such ship stored here"}
	for hangar in ShipStorage.all_of(station):
		for record in hangar.stored():
			if record.object_id != craft_id:
				continue
			var why := ShipLaunch.craft_refusal(hangar, record, trader)
			return {"why": why} if why else {"hangar": hangar, "record": record}
	return {"why": "no such ship stored here"}


## A hold for [param record]'s cargo, to trade with, sized as its type's (the
## CargoHold node in its scene). Not in the tree, so the server only changes
## it; write_back puts what it holds after the trade into the record. [param owner]: whose its
## unlisted cargo is (CargoHold.payer); needed to take, sell or ask whose it is.
static func hold_of(record: ObjectRecord, owner: CargoLot = null) -> CargoHold:
	var hold := CargoHold.new()
	hold.payer = owner
	hold.capacity_m3 = capacity_of(record)
	if record.cargo:
		hold.restore(record.cargo.units, record.cargo.lots, true)  # Loading the world warned already.
	return hold


## Puts what [param hold] (from hold_of) has into [param record], and frees it.
## A record with no cargo gets some only when it holds something now: an empty
## one on a type with no hold would be warned about at every load.
static func write_back(record: ObjectRecord, hold: CargoHold) -> void:
	var units := hold.contents()
	var lots := hold.lots()
	hold.free()
	if record.cargo == null:
		if not units.values().any(func(count: int) -> bool: return count > 0):
			return
		record.cargo = ObjectRecord.Cargo.new()
	record.cargo.units = units
	record.cargo.lots = lots


## Who owns the ship [param record], kept at [param station] (ShipStorage.ownership_of).
static func ownership_of(station: SpaceObject, record: ObjectRecord) -> ShipOwnership:
	for hangar in ShipStorage.all_of(station):
		if record in hangar.stored():
			return hangar.ownership_of(record)
	return ShipOwnership.resolve(record.ownership, record.faction_id)


## Cubic metres of hold a ship of [param record]'s type has (0: none, -1: infinite).
static func capacity_of(record: ObjectRecord) -> float:
	return float(Content.registry.scene_property(record.content_id, &"capacity_m3", 0.0, ^"CargoHold"))


## Whether [param record] is a ship to carry goods in, not a fighter.
static func is_cargo_ship(record: ObjectRecord) -> bool:
	var capacity := capacity_of(record)
	return capacity < 0.0 or capacity >= CARGO_SHIP_M3


## Rows for [param character]'s trade screen (sent to their client alone, by
## Purse): each stored ship at the station they are aboard that they may trade
## with, {id, content_id, hangar, cargo (good ID -> units), yours, factions and lots (Purse.whose), capacity}, oldest
## first. None where the station has no market or it trades nothing (an arena's
## Babylon 5). A stocked ship with no ID yet is left out: it holds nothing.
static func rows_for(character: Character) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var station := character.current_ship if character else null
	var market := station.get_component(Market) as Market if station else null
	if market == null or market.goods().is_empty() or not market.serves(character):
		return out  # Market.trade would refuse every trade.
	var reserve := LaunchReserve.new(station as Ship, character)
	for hangar in ShipStorage.all_of(station):
		for record in hangar.stored():
			if record.object_id == 0 or ShipLaunch.craft_refusal(hangar, record, character, reserve) != "":
				continue
			var capacity := capacity_of(record)
			var cargo := {}
			if record.cargo:
				for id: StringName in record.cargo.units:
					if record.cargo.units[id] > 0:
						cargo[id] = record.cargo.units[id]
			if capacity == 0.0 or (capacity > 0.0 and capacity < MIN_LISTED_M3 and cargo.is_empty()):
				continue
			var row := {"id": record.object_id, "content_id": String(record.content_id),
					"hangar": hangar.display_name(), "cargo": cargo, "capacity": capacity, "yours": {}, "factions": {}, "lots": {}}
			if not cargo.is_empty():
				var hold := hold_of(record, CargoPayers.owner_by(hangar.ownership_of(record), station.galaxy))
				row.merge(Purse.whose(hold, character), true)
				hold.free()
			out.append(row)
	return out
